//======================================================================
// tb_traffic_controller.sv
//
// Self-checking testbench for the 4-way junction controller.
//
// Timing is scaled down from the real values so a full cycle takes a
// few hundred clocks. The ratios between the phases are preserved, so
// every behaviour under test is the same one that runs on the board.
//
// Scenarios:
//   1  reset and power-up all-red
//   2  free-running cycle with no demand      -> minimum green
//   3  rolling extension from S2/S3           -> green grows
//   4  saturated demand                       -> capped at T_G_MAX
//   5  gap lockout                            -> late arrival ignored
//   6  pedestrian call latched during green   -> served in all-red
//   7  pedestrian call during its own service -> deferred a cycle
//   8  conflict monitor trip                  -> latching fault
//
// A background monitor runs for the whole simulation and fails on any
// conflicting green, any missing yellow, or any walk without all-red.
//======================================================================
`timescale 1ns/1ps
`default_nettype none

module tb_traffic_controller;

  import traffic_pkg::*;

  //--------------------------------------------------------------------
  // Scaled timing
  //--------------------------------------------------------------------
  localparam int unsigned T_INIT  = 2;
  localparam int unsigned T_G_MIN = 5;
  localparam int unsigned T_G_MAX = 12;
  localparam int unsigned T_EXT   = 3;
  localparam int unsigned T_GAP   = 2;
  localparam int unsigned T_YEL   = 2;
  localparam int unsigned T_AR    = 2;
  localparam int unsigned T_WALK  = 5;

  localparam int unsigned TICK_DIV = 10;   // clocks per simulated second
  localparam time         CLK_P    = 10ns;

  //--------------------------------------------------------------------
  // DUT signals
  //--------------------------------------------------------------------
  logic       clk = 1'b0;
  logic       rst_n;
  logic       tick;
  sensors_t   sens;
  logic       ext_fault;

  lamp_e      ns_lamp, ew_lamp;
  logic       walk_ns, walk_ew, fault;
  state_e     state;
  logic [7:0] sec_cnt, green_lim;

  int unsigned errors   = 0;
  int unsigned checks   = 0;

  always #(CLK_P/2) clk = ~clk;

  //--------------------------------------------------------------------
  // Instances
  //--------------------------------------------------------------------
  tick_gen #(.DIV(TICK_DIV)) u_tick (
    .clk_i(clk), .rst_ni(rst_n), .tick_o(tick)
  );

  traffic_controller #(
    .T_INIT (T_INIT),  .T_G_MIN(T_G_MIN), .T_G_MAX(T_G_MAX),
    .T_EXT  (T_EXT),   .T_GAP  (T_GAP),   .T_YEL  (T_YEL),
    .T_AR   (T_AR),    .T_WALK (T_WALK)
  ) dut (
    .clk_i         (clk),
    .rst_ni        (rst_n),
    .tick_1hz_i    (tick),
    .sens_i        (sens),
    .ext_fault_i   (ext_fault),
    .ns_lamp_o     (ns_lamp),
    .ew_lamp_o     (ew_lamp),
    .ped_ns_walk_o (walk_ns),
    .ped_ew_walk_o (walk_ew),
    .state_o       (state),
    .sec_cnt_o     (sec_cnt),
    .green_lim_o   (green_lim),
    .fault_o       (fault)
  );

  //--------------------------------------------------------------------
  // Reporting helpers
  //--------------------------------------------------------------------
  function automatic void check(input bit cond, input string msg);
    checks++;
    if (!cond) begin
      errors++;
      $display("  [FAIL] %s   (t=%0t)", msg, $time);
    end
  endfunction

  function automatic void note(input string msg);
    $display("  [ok]   %s", msg);
  endfunction

  function automatic void banner(input string msg);
    $display("\n=== %s ===", msg);
  endfunction

  //--------------------------------------------------------------------
  // Stimulus helpers
  //--------------------------------------------------------------------
  task automatic clear_sensors();
    sens <= '0;
  endtask

  // Advance one clock and settle past the non-blocking update region.
  // Sampling straight after @(posedge clk) reads the pre-edge value of
  // every registered signal, which silently costs a tick in every
  // duration measurement.
  task automatic step();
    @(posedge clk);
    #1ns;
  endtask

  task automatic wait_ticks(input int unsigned n);
    repeat (n) @(posedge tick);
    step();
  endtask

  // Wait until the DUT enters `target`, failing after `timeout` ticks.
  task automatic wait_state(input state_e target, input int unsigned timeout);
    int unsigned t = 0;
    // Settling inside the loop matters: without it the loop only notices
    // the new state one tick late, and every phase measured afterwards
    // comes up one tick short.
    while (state != target) begin
      @(posedge tick);
      step();
      t++;
      if (t > timeout) begin
        errors++;
        $display("  [FAIL] timeout waiting for %s, stuck in %s (t=%0t)",
                 target.name(), state.name(), $time);
        return;
      end
    end
    step();
  endtask

  // Measure how many ticks the DUT spends in its current state.
  task automatic measure_phase(output state_e observed, output int unsigned ticks);
    observed = state;
    ticks    = 0;
    while (state == observed) begin
      @(posedge tick);
      step();
      if (state == observed) ticks++;
    end
    ticks++;  // count the tick that caused the exit
  endtask

  task automatic do_reset();
    rst_n     <= 1'b0;
    ext_fault <= 1'b0;
    clear_sensors();
    repeat (4) @(posedge clk);
    rst_n <= 1'b1;
    @(posedge clk);
  endtask

  //--------------------------------------------------------------------
  // Background safety monitor
  //--------------------------------------------------------------------
  always @(posedge clk) if (rst_n) begin
    if ((ns_lamp == LAMP_GREEN) && (ew_lamp == LAMP_GREEN)) begin
      errors++;
      $display("  [FAIL] MONITOR: conflicting greens at t=%0t", $time);
    end
    if ((walk_ns || walk_ew) &&
        !((ns_lamp == LAMP_RED) && (ew_lamp == LAMP_RED))) begin
      errors++;
      $display("  [FAIL] MONITOR: walk without all-red at t=%0t", $time);
    end
  end

  // Green must always be followed by yellow on the same axis. The
  // history is cleared while reset is low, otherwise yanking the DUT out
  // of a green phase with a reset would look like a skipped yellow.
  lamp_e ns_prev, ew_prev;
  always @(posedge clk) if (!rst_n) begin
    ns_prev <= LAMP_RED;
    ew_prev <= LAMP_RED;
  end else begin
    // A fault is the one legitimate way to leave green without a yellow:
    // a tripped conflict monitor must kill the green immediately.
    if ((ns_prev == LAMP_GREEN) && (ns_lamp != LAMP_GREEN) &&
        (ns_lamp != LAMP_YELLOW) && !fault) begin
      errors++;
      $display("  [FAIL] MONITOR: NS green -> %s, skipped yellow (t=%0t)",
               ns_lamp.name(), $time);
    end
    if ((ew_prev == LAMP_GREEN) && (ew_lamp != LAMP_GREEN) &&
        (ew_lamp != LAMP_YELLOW) && !fault) begin
      errors++;
      $display("  [FAIL] MONITOR: EW green -> %s, skipped yellow (t=%0t)",
               ew_lamp.name(), $time);
    end
    ns_prev <= ns_lamp;
    ew_prev <= ew_lamp;
  end

  //--------------------------------------------------------------------
  // Test body
  //--------------------------------------------------------------------
  state_e      ph;
  int unsigned dur;
  logic [7:0]  lim_before, lim_quiet, sec_at_start;

  initial begin
    $dumpfile("sim/traffic.vcd");
    $dumpvars(0, tb_traffic_controller);

    $display("\n########## traffic_controller testbench ##########");

    //------------------------------------------------------------------
    banner("1. Reset and power-up all-red");
    //------------------------------------------------------------------
    do_reset();
    check(state == S_INIT,        "starts in S_INIT after reset");
    check(ns_lamp == LAMP_RED,    "NS red during init");
    check(ew_lamp == LAMP_RED,    "EW red during init");
    check(!walk_ns && !walk_ew,   "no walk during init");

    measure_phase(ph, dur);
    check(ph == S_INIT && dur == T_INIT,
          $sformatf("init held %0d ticks, expected %0d", dur, T_INIT));
    check(state == S_NS_GREEN,    "init advances to NS green");
    note("power-up sequence correct");

    //------------------------------------------------------------------
    banner("2. Free-running cycle, no demand");
    //------------------------------------------------------------------
    clear_sensors();

    measure_phase(ph, dur);
    check(ph == S_NS_GREEN && dur == T_G_MIN,
          $sformatf("NS green %0d ticks, expected T_G_MIN=%0d", dur, T_G_MIN));

    measure_phase(ph, dur);
    check(ph == S_NS_YELLOW && dur == T_YEL,
          $sformatf("NS yellow %0d ticks, expected %0d", dur, T_YEL));

    measure_phase(ph, dur);
    check(ph == S_ALL_RED_1 && dur == T_AR,
          $sformatf("all-red 1 %0d ticks, expected %0d (no ped call)", dur, T_AR));

    measure_phase(ph, dur);
    check(ph == S_EW_GREEN && dur == T_G_MIN,
          $sformatf("EW green %0d ticks, expected T_G_MIN=%0d", dur, T_G_MIN));

    measure_phase(ph, dur);
    check(ph == S_EW_YELLOW && dur == T_YEL, "EW yellow duration");

    measure_phase(ph, dur);
    check(ph == S_ALL_RED_2 && dur == T_AR,  "all-red 2 duration");
    check(state == S_NS_GREEN, "cycle wraps back to NS green");
    note("full six-state cycle verified");

    //------------------------------------------------------------------
    banner("3. Rolling extension from mid/far sensors");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_NS_GREEN, 20);

    // Hold the northbound mid sensor through the minimum green, then
    // release it. The phase must run longer than T_G_MIN but stop well
    // short of the ceiling.
    sens.north.s2 <= 1'b1;
    wait_ticks(T_G_MIN + 1);
    check(state == S_NS_GREEN, "green still active past T_G_MIN with demand");
    check(green_lim > T_G_MIN[7:0],
          $sformatf("green target extended to %0d", green_lim));
    clear_sensors();

    measure_phase(ph, dur);
    check(ph == S_NS_GREEN, "still measuring the same green phase");
    check(state == S_NS_YELLOW, "green terminated into yellow");
    note("extension granted then released cleanly");

    //------------------------------------------------------------------
    banner("4. Saturated demand hits the max-green ceiling");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_NS_GREEN, 20);

    // Every northbound and southbound sensor permanently active.
    sens.north <= '{s1:1'b1, s2:1'b1, s3:1'b1};
    sens.south <= '{s1:1'b1, s2:1'b1, s3:1'b1};

    measure_phase(ph, dur);
    check(ph == S_NS_GREEN, "measured the NS green phase");
    check(dur == T_G_MAX,
          $sformatf("saturated green lasted %0d ticks, expected cap %0d",
                    dur, T_G_MAX));
    check(state == S_NS_YELLOW, "capped green still falls through yellow");
    clear_sensors();
    note("fairness ceiling enforced under permanent demand");

    //------------------------------------------------------------------
    banner("5. Gap lockout ignores a late arrival");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_NS_GREEN, 20);

    // S1 stays on for the whole test. It represents a vehicle standing
    // at the line, which keeps the axis "occupied" so the phase cannot
    // gap out, but it must never grant an extension by itself.
    sens.north.s1 <= 1'b1;

    // Earn one extension, then go quiet for a full gap window.
    sens.north.s2 <= 1'b1;
    wait_ticks(T_G_MIN);
    sens.north.s2 <= 1'b0;
    lim_before = green_lim;
    check(lim_before > T_G_MIN[7:0],
          $sformatf("extension granted, target now %0d", lim_before));

    wait_ticks(T_GAP + 1);
    lim_quiet = green_lim;

    // A late vehicle on the far sensor now arrives. The gap window has
    // already expired, so it must not move the target.
    sens.north.s3 <= 1'b1;
    wait_ticks(2);
    check(green_lim == lim_quiet,
          $sformatf("late arrival left target at %0d (was %0d before it arrived)",
                    green_lim, lim_quiet));
    check(state == S_NS_GREEN, "phase still running, capped by T_G_MAX only");

    // With S1 still asserted the phase can only end at the ceiling. Most
    // of it has already elapsed, so compare against the total, not the
    // remaining ticks.
    sec_at_start = sec_cnt;
    measure_phase(ph, dur);
    check(ph == S_NS_GREEN, "measured the NS green phase");
    check((sec_at_start + 8'(dur)) == T_G_MAX[7:0],
          $sformatf("locked-out green ran to the ceiling: %0d + %0d = %0d",
                    sec_at_start, dur, sec_at_start + 8'(dur)));
    clear_sensors();
    note("post-gap arrival does not re-extend the phase");

    //------------------------------------------------------------------
    banner("6. Pedestrian call latched during green");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_NS_GREEN, 20);

    // Press the north button during green and release immediately.
    sens.ped_n <= 1'b1;
    wait_ticks(1);
    sens.ped_n <= 1'b0;

    check(state == S_NS_GREEN, "ped call does not interrupt a running green");

    wait_state(S_ALL_RED_1, 30);
    check(walk_ns, "walk indication asserted in all-red phase 1");
    check(ns_lamp == LAMP_RED && ew_lamp == LAMP_RED,
          "both axes red while pedestrians cross");

    measure_phase(ph, dur);
    check(ph == S_ALL_RED_1 && dur == T_WALK,
          $sformatf("served all-red lasted %0d ticks, expected T_WALK=%0d",
                    dur, T_WALK));
    check(!walk_ns, "walk cleared once the phase ends");
    note("call latched, deferred and served correctly");

    //------------------------------------------------------------------
    banner("7. Call raised during its own service rolls over");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_ALL_RED_1, 30);

    // Nobody called ahead of this phase, so it is the short T_AR one.
    // A press landing now is too late to be served here.
    check(!walk_ns, "no walk without a prior call");
    sens.ped_n <= 1'b1;
    wait_ticks(1);
    sens.ped_n <= 1'b0;
    check(!walk_ns, "late press does not stretch the current phase");

    // It must not be dropped either: the pending bit carries it into the
    // next pass through all-red phase 1.
    wait_state(S_EW_GREEN,  30);
    wait_state(S_ALL_RED_1, 60);
    check(walk_ns, "rolled-over call served on the following cycle");

    measure_phase(ph, dur);
    check(ph == S_ALL_RED_1 && dur == T_WALK,
          $sformatf("rolled-over service lasted %0d ticks, expected %0d",
                    dur, T_WALK));
    note("a press is never silently lost");

    //------------------------------------------------------------------
    banner("8. Conflict monitor trip latches the fault state");
    //------------------------------------------------------------------
    do_reset();
    wait_state(S_NS_GREEN, 20);

    ext_fault <= 1'b1;
    repeat (4) @(posedge clk);
    ext_fault <= 1'b0;

    check(state == S_FAULT, "fault input forces S_FAULT");
    check(fault,             "fault flag is sticky");

    wait_ticks(6);
    check(state == S_FAULT,  "fault does not self-clear");
    check(ns_lamp != LAMP_GREEN && ew_lamp != LAMP_GREEN,
          "no green output while faulted");

    do_reset();
    check(state == S_INIT,   "reset recovers from fault");
    check(!fault,            "fault flag cleared by reset");
    note("fault handling verified");

    //------------------------------------------------------------------
    // Summary
    //------------------------------------------------------------------
    repeat (20) @(posedge clk);
    $display("\n##################################################");
    $display("  checks run : %0d", checks);
    $display("  failures   : %0d", errors);
    if (errors == 0) $display("  RESULT     : PASS");
    else             $display("  RESULT     : FAIL");
    $display("##################################################\n");

    if (errors != 0) $fatal(1, "testbench failed");
    $finish;
  end

  //--------------------------------------------------------------------
  // Global watchdog
  //--------------------------------------------------------------------
  initial begin
    #2ms;
    $display("  [FAIL] global timeout");
    $fatal(1, "watchdog expired");
  end

endmodule

`default_nettype wire
