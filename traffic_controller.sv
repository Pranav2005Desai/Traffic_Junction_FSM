//======================================================================
// traffic_controller.sv
//
// 4-way traffic junction controller, implemented as a Moore FSM.
//
// Cycle:  INIT -> NS_GREEN -> NS_YELLOW -> ALL_RED_1
//              -> EW_GREEN -> EW_YELLOW -> ALL_RED_2 -> NS_GREEN ...
//
// The FSM is tick-synchronous: phase transitions are evaluated only on
// tick_1hz_i, and against the count the tick is about to produce. A
// phase parameterised as T seconds therefore lasts exactly T ticks.
// The only ungated transition is the fault trip, which must be
// immediate.
//
// Actuation:
//   * Each green runs a minimum time, then extends in T_EXT quanta
//     whenever a mid (S2) or far (S3) sensor on the green axis fires,
//     up to a hard T_G_MAX ceiling.
//   * Extension locks out after T_GAP consecutive quiet seconds, so a
//     trickle of late arrivals cannot ratchet the phase open.
//   * T_G_MAX is unconditional: neither axis can starve the other.
//
// Pedestrians:
//   * A call is latched and served in the next all-red phase for its
//     axis. It never interrupts a running green.
//   * A call pressed during the phase that serves it is held in a
//     pending bit and served one full cycle later, rather than being
//     dropped.
//
// Safety:
//   * The lamps are decoded from the state register alone, so
//     conflicting greens are not representable.
//   * ext_fault_i (external conflict monitor / watchdog) forces a
//     latching S_FAULT showing flashing red. Recovery is by reset only.
//======================================================================
`default_nettype none

module traffic_controller
  import traffic_pkg::*;
#(
  parameter int unsigned T_INIT  = DEF_T_INIT,
  parameter int unsigned T_G_MIN = DEF_T_G_MIN,
  parameter int unsigned T_G_MAX = DEF_T_G_MAX,
  parameter int unsigned T_EXT   = DEF_T_EXT,
  parameter int unsigned T_GAP   = DEF_T_GAP,
  parameter int unsigned T_YEL   = DEF_T_YEL,
  parameter int unsigned T_AR    = DEF_T_AR,
  parameter int unsigned T_WALK  = DEF_T_WALK
)(
  input  var logic       clk_i,
  input  var logic       rst_ni,        // active-low synchronous reset
  input  var logic       tick_1hz_i,    // one-clock pulse, once per second
  input  var sensors_t   sens_i,        // vehicle + pedestrian inputs
  input  var logic       ext_fault_i,   // external conflict monitor trip

  output var lamp_e      ns_lamp_o,     // north-south signal head
  output var lamp_e      ew_lamp_o,     // east-west signal head
  output var logic       ped_ns_walk_o, // north-south walk indication
  output var logic       ped_ew_walk_o, // east-west walk indication
  output var state_e     state_o,       // current state (debug / display)
  output var logic [7:0] sec_cnt_o,     // whole seconds elapsed in state
  output var logic [7:0] green_lim_o,   // current rolling green target
  output var logic       fault_o        // sticky fault indication
);

  //--------------------------------------------------------------------
  // Elaboration-time parameter sanity. Free in hardware.
  //--------------------------------------------------------------------
  initial begin
    if (T_G_MAX < T_G_MIN)
      $fatal(1, "traffic_controller: T_G_MAX (%0d) must be >= T_G_MIN (%0d)",
             T_G_MAX, T_G_MIN);
    if (T_YEL == 0) $fatal(1, "traffic_controller: T_YEL must be non-zero");
    if (T_AR  == 0) $fatal(1, "traffic_controller: T_AR must be non-zero");
    if (T_G_MAX > 255) $fatal(1, "traffic_controller: timers must fit in 8 bits");
  end

  //--------------------------------------------------------------------
  // State and timers
  //--------------------------------------------------------------------
  state_e      state_q, state_d;
  logic [7:0]  sec_cnt_q;    // whole seconds completed in this state
  logic [7:0]  green_lim_q;  // rolling green target, seconds
  logic [7:0]  gap_cnt_q;    // consecutive quiet seconds during green
  logic        fault_q;

  // The count this tick is about to produce. Comparing against this,
  // rather than the current value, is what makes a T-second phase last
  // exactly T ticks.
  logic [7:0] elapsed;
  assign elapsed = sec_cnt_q + 8'd1;

  //--------------------------------------------------------------------
  // Derived sensor conditions
  //--------------------------------------------------------------------
  // Any vehicle anywhere on an axis (both approaches, all three sensors)
  logic ns_traffic, ew_traffic;
  assign ns_traffic = |{sens_i.north, sens_i.south};
  assign ew_traffic = |{sens_i.east,  sens_i.west};

  // Only mid and far sensors grant an extension. The nearest sensor sees
  // the standing queue discharging, which the minimum green already
  // covers, so it must not re-trigger extensions.
  logic ns_ext_detect, ew_ext_detect;
  assign ns_ext_detect = sens_i.north.s2 | sens_i.north.s3 |
                         sens_i.south.s2 | sens_i.south.s3;
  assign ew_ext_detect = sens_i.east.s2  | sens_i.east.s3  |
                         sens_i.west.s2  | sens_i.west.s3;

  logic in_green;
  assign in_green = (state_q == S_NS_GREEN) || (state_q == S_EW_GREEN);

  logic green_traffic, green_ext_detect;
  assign green_traffic    = (state_q == S_NS_GREEN) ? ns_traffic    : ew_traffic;
  assign green_ext_detect = (state_q == S_NS_GREEN) ? ns_ext_detect : ew_ext_detect;

  logic ext_locked;
  assign ext_locked = (gap_cnt_q >= T_GAP[7:0]);

  //--------------------------------------------------------------------
  // Pedestrian call latches
  //
  //   *_ped_q    a call waiting to be served in the next all-red phase
  //   *_pend_q   a call that arrived during its own serving phase and
  //              must roll over to the following cycle
  //--------------------------------------------------------------------
  logic ns_ped_q, ns_ped_d, ns_pend_q, ns_pend_d;
  logic ew_ped_q, ew_ped_d, ew_pend_q, ew_pend_d;

  logic ns_press, ew_press;
  assign ns_press = sens_i.ped_n | sens_i.ped_s;
  assign ew_press = sens_i.ped_e | sens_i.ped_w;

  //--------------------------------------------------------------------
  // Exit conditions
  //--------------------------------------------------------------------
  // Green ends when the rolling target is met and the axis is clear, or
  // unconditionally at the ceiling.
  logic green_done;
  assign green_done = ((elapsed >= green_lim_q) && !green_traffic) ||
                      (elapsed >= T_G_MAX[7:0]);

  // All-red holds for the clearance minimum, stretched to the full walk
  // interval when a pedestrian call is being served.
  logic ar1_done, ar2_done;
  assign ar1_done = (elapsed >= T_AR[7:0]) &&
                    (!ns_ped_q || (elapsed >= T_WALK[7:0]));
  assign ar2_done = (elapsed >= T_AR[7:0]) &&
                    (!ew_ped_q || (elapsed >= T_WALK[7:0]));

  //--------------------------------------------------------------------
  // Next-state logic
  //--------------------------------------------------------------------
  always_comb begin
    state_d = state_q;

    if (tick_1hz_i) begin
      unique case (state_q)
        S_INIT      : if (elapsed >= T_INIT[7:0]) state_d = S_NS_GREEN;
        S_NS_GREEN  : if (green_done)             state_d = S_NS_YELLOW;
        S_NS_YELLOW : if (elapsed >= T_YEL[7:0])  state_d = S_ALL_RED_1;
        S_ALL_RED_1 : if (ar1_done)               state_d = S_EW_GREEN;
        S_EW_GREEN  : if (green_done)             state_d = S_EW_YELLOW;
        S_EW_YELLOW : if (elapsed >= T_YEL[7:0])  state_d = S_ALL_RED_2;
        S_ALL_RED_2 : if (ar2_done)               state_d = S_NS_GREEN;
        S_FAULT     : state_d = S_FAULT;   // recover by reset only
        default     : state_d = S_FAULT;   // unreachable encoding -> safe
      endcase
    end

    // A tripped conflict monitor overrides everything, immediately.
    if (ext_fault_i || fault_q) state_d = S_FAULT;
  end

  logic state_changing;
  assign state_changing = (state_d != state_q);

  //--------------------------------------------------------------------
  // State register and phase timers
  //--------------------------------------------------------------------
  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      state_q     <= S_INIT;
      sec_cnt_q   <= '0;
      green_lim_q <= T_G_MIN[7:0];
      gap_cnt_q   <= '0;
      fault_q     <= 1'b0;
    end else begin
      state_q <= state_d;

      if (ext_fault_i) fault_q <= 1'b1;

      if (state_changing) begin
        // Entering a new state: restart every phase timer.
        sec_cnt_q   <= '0;
        green_lim_q <= T_G_MIN[7:0];
        gap_cnt_q   <= '0;
      end else if (tick_1hz_i) begin
        sec_cnt_q <= elapsed;

        // Rolling green extension, only once the minimum green is met.
        if (in_green && (elapsed >= T_G_MIN[7:0])) begin
          if (green_ext_detect && !ext_locked) begin
            green_lim_q <= ((elapsed + T_EXT[7:0]) > T_G_MAX[7:0])
                           ? T_G_MAX[7:0]
                           : (elapsed + T_EXT[7:0]);
            gap_cnt_q   <= '0;
          end else begin
            gap_cnt_q <= gap_cnt_q + 8'd1;
          end
        end
      end
    end
  end

  //--------------------------------------------------------------------
  // Pedestrian latch update
  //
  // Presses outside the serving phase arm the latch directly. Presses
  // during the serving phase go to the pending bit, which is handed to
  // the latch as the phase ends, so the call is served one cycle later
  // instead of being lost.
  //--------------------------------------------------------------------
  always_comb begin
    ns_ped_d  = ns_ped_q;
    ns_pend_d = ns_pend_q;
    if (state_q == S_ALL_RED_1) begin
      if (ns_press) ns_pend_d = 1'b1;
      if (state_d != S_ALL_RED_1) begin
        ns_ped_d  = ns_pend_d;   // carry any pending call forward
        ns_pend_d = 1'b0;
      end
    end else if (ns_press) begin
      ns_ped_d = 1'b1;
    end

    ew_ped_d  = ew_ped_q;
    ew_pend_d = ew_pend_q;
    if (state_q == S_ALL_RED_2) begin
      if (ew_press) ew_pend_d = 1'b1;
      if (state_d != S_ALL_RED_2) begin
        ew_ped_d  = ew_pend_d;
        ew_pend_d = 1'b0;
      end
    end else if (ew_press) begin
      ew_ped_d = 1'b1;
    end
  end

  always_ff @(posedge clk_i) begin
    if (!rst_ni) begin
      ns_ped_q  <= 1'b0;
      ns_pend_q <= 1'b0;
      ew_ped_q  <= 1'b0;
      ew_pend_q <= 1'b0;
    end else begin
      ns_ped_q  <= ns_ped_d;
      ns_pend_q <= ns_pend_d;
      ew_ped_q  <= ew_ped_d;
      ew_pend_q <= ew_pend_d;
    end
  end

  //--------------------------------------------------------------------
  // Output decode (Moore: a pure function of the state register)
  //--------------------------------------------------------------------
  logic flash_q;  // 1 Hz square wave for the fault indication
  always_ff @(posedge clk_i) begin
    if (!rst_ni)         flash_q <= 1'b1;
    else if (tick_1hz_i) flash_q <= ~flash_q;
  end

  always_comb begin
    unique case (state_q)
      S_NS_GREEN  : begin ns_lamp_o = LAMP_GREEN;  ew_lamp_o = LAMP_RED;    end
      S_NS_YELLOW : begin ns_lamp_o = LAMP_YELLOW; ew_lamp_o = LAMP_RED;    end
      S_EW_GREEN  : begin ns_lamp_o = LAMP_RED;    ew_lamp_o = LAMP_GREEN;  end
      S_EW_YELLOW : begin ns_lamp_o = LAMP_RED;    ew_lamp_o = LAMP_YELLOW; end
      S_FAULT     : begin
                      ns_lamp_o = flash_q ? LAMP_RED : LAMP_OFF;
                      ew_lamp_o = flash_q ? LAMP_RED : LAMP_OFF;
                    end
      default     : begin ns_lamp_o = LAMP_RED;    ew_lamp_o = LAMP_RED;    end
    endcase
  end

  assign ped_ns_walk_o = (state_q == S_ALL_RED_1) && ns_ped_q;
  assign ped_ew_walk_o = (state_q == S_ALL_RED_2) && ew_ped_q;

  assign state_o     = state_q;
  assign sec_cnt_o   = sec_cnt_q;
  assign green_lim_o = green_lim_q;
  assign fault_o     = fault_q;

  //--------------------------------------------------------------------
  // Safety and fairness assertions (simulation only)
  //--------------------------------------------------------------------
`ifndef SYNTHESIS
  // The cardinal property: never two conflicting greens.
  a_no_conflicting_green : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    !((ns_lamp_o == LAMP_GREEN) && (ew_lamp_o == LAMP_GREEN))
  ) else $error("SAFETY VIOLATION: NS and EW green simultaneously");

  // Green may only be left via yellow. Dropping straight to the fault
  // state, or being reset, are the two legitimate exceptions: a tripped
  // conflict monitor must kill green immediately, not politely.
  a_ns_green_falls_through_yellow : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    (ns_lamp_o == LAMP_GREEN) |=>
      ((ns_lamp_o == LAMP_GREEN)  ||
       (ns_lamp_o == LAMP_YELLOW) ||
       (state_q   == S_FAULT)     ||
       (state_q   == S_INIT))
  ) else $error("SAFETY VIOLATION: NS green did not fall through yellow");

  a_ew_green_falls_through_yellow : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    (ew_lamp_o == LAMP_GREEN) |=>
      ((ew_lamp_o == LAMP_GREEN)  ||
       (ew_lamp_o == LAMP_YELLOW) ||
       (state_q   == S_FAULT)     ||
       (state_q   == S_INIT))
  ) else $error("SAFETY VIOLATION: EW green did not fall through yellow");

  // A walk indication is only ever legal with both axes red.
  a_walk_only_in_all_red : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    (ped_ns_walk_o || ped_ew_walk_o) |->
      ((ns_lamp_o == LAMP_RED) && (ew_lamp_o == LAMP_RED))
  ) else $error("SAFETY VIOLATION: walk asserted without all-red");

  // Fairness: no green phase may exceed the hard ceiling.
  a_max_green_cap : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    in_green |-> (sec_cnt_q < T_G_MAX[7:0])
  ) else $error("FAIRNESS VIOLATION: green exceeded T_G_MAX");

  // No green output while faulted.
  a_no_green_in_fault : assert property (
    @(posedge clk_i) disable iff (!rst_ni)
    (state_q == S_FAULT) |->
      ((ns_lamp_o != LAMP_GREEN) && (ew_lamp_o != LAMP_GREEN))
  ) else $error("SAFETY VIOLATION: green output while faulted");
`endif

endmodule

`default_nettype wire
