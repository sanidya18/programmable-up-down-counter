module tb_udc_modified;

    // =========================================================================
    // DUT INTERFACE
    // =========================================================================

    reg  clk, ncs, reset, nwr, nrd, a0, a1, start;

    wire [7:0] cout;
    wire       err, dir, ec;

    wire [7:0] din;
    reg        tb_drv_oe;
    reg  [7:0] tb_data_out;

    assign din = tb_drv_oe ? tb_data_out : 8'bz;

    udc_modified DUT (
        .clk(clk), .reset(reset), .ncs(ncs), .nwr(nwr), .nrd(nrd),
        .a0(a0), .a1(a1), .start(start),
        .cout(cout), .err(err), .dir(dir), .ec(ec), .din(din)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end


    // =========================================================================
    // LOGIC's reference registers
    // =========================================================================

    reg [7:0] plr, ulr, llr, ccr;

    reg [7:0] r_cout;
    reg       r_dir, r_err, r_ec;
    reg [1:0] r_state;
    reg [7:0] r_cycle;

    reg       r_start_pulse;

    localparam R_IDLE = 2'd0, R_UP1 = 2'd1, R_DOWN = 2'd2, R_UP2 = 2'd3;

    wire wr_en_ref = (~nwr) & (~ncs);
    wire rd_en_ref = (~ncs) & (~nrd) & nwr;

    reg [7:0] din_read;


    // =========================================================================
    // TASK : LOGIC  (reference model)
    // =========================================================================

    task LOGIC;
        begin
            forever begin
                @(posedge clk);

                if (!ncs) begin
                    if (reset) begin
                        plr <= 8'b0;
                        ulr <= 8'hFF;
                        llr <= 8'b0;
                        ccr <= 8'b0;

                        r_cout  <= 8'd0;
                        r_dir   <= 1'b0;
                        r_err   <= 1'b0;
                        r_ec    <= 1'b0;
                        r_cycle <= 8'd0;
                        r_state <= R_IDLE;
                    end
                    else begin
                        if (wr_en_ref) begin
                            case ({a1,a0})
                                2'b00: plr <= din;
                                2'b01: ulr <= din;
                                2'b10: llr <= din;
                                2'b11: ccr <= din;
                            endcase
                        end

                        if (rd_en_ref) begin
                            case ({a1,a0})
                                2'b00: din_read <= plr;
                                2'b01: din_read <= ulr;
                                2'b10: din_read <= llr;
                                2'b11: din_read <= ccr;
                            endcase
                        end

                        if (r_start_pulse) begin
                            if (plr < llr)      r_err <= 1'b1;
                            else if (plr > ulr) r_err <= 1'b1;
                            else                r_err <= 1'b0;
                        end

                        r_ec <= 1'b0;

                        if (r_start_pulse && (r_state == R_IDLE)) begin
                            if (plr < llr || plr > ulr) begin
                                r_state <= R_IDLE;
                            end
                            else if (ccr == 8'd0) begin
                                r_cout  <= 8'd0;
                                r_ec    <= 1'b1;
                                r_state <= R_IDLE;
                                r_cycle <= 8'd0;
                            end
                            else begin
                                r_cout  <= plr;
                                r_dir   <= 1'b1;
                                r_cycle <= 8'd0;
                                r_state <= R_UP1;
                            end
                        end
                        else begin
                            case (r_state)
                                R_IDLE: ;

                                R_UP1: begin
                                    r_dir <= 1'b1;
                                    if (r_cout == ulr) begin
                                        r_state <= R_DOWN;
                                        r_dir   <= 1'b0;
                                        if (r_cout != llr)
                                            r_cout <= r_cout - 8'd1;
                                    end else begin
                                        r_cout <= r_cout + 8'd1;
                                    end
                                end

                                R_DOWN: begin
                                    r_dir <= 1'b0;
                                    if (r_cout == llr) begin
                                        r_state <= R_UP2;
                                        r_dir   <= 1'b1;
                                        if (r_cout != plr)
                                            r_cout <= r_cout + 8'd1;
                                    end else begin
                                        r_cout <= r_cout - 8'd1;
                                    end
                                end

                                R_UP2: begin
                                    r_dir <= 1'b1;
                                    if (r_cout == plr) begin
                                        if ((r_cycle + 8'd1) == ccr) begin
                                            r_state <= R_IDLE;
                                            r_ec    <= 1'b1;
                                        end else begin
                                            r_cycle <= r_cycle + 8'd1;
                                            r_state <= R_UP1;
                                            if (r_cout != ulr)
                                                r_cout <= r_cout + 8'd1;
                                        end
                                    end else begin
                                        r_cout <= r_cout + 8'd1;
                                    end
                                end

                                default: r_state <= R_IDLE;
                            endcase
                        end
                    end
                end
            end
        end
    endtask


    // =========================================================================
    // TASK : COMPARE
    // =========================================================================

    // Starts checking after the first reset, so power-up X values are not
    // counted as matches. Outputs are checked every clock, along with the
    // four registers and the read data on din.
    integer checks, errors, tc_errors, tc_fails;
    reg     checking, verbose;

    task CHECK;
        input ok;
        input [8*8-1:0] name;
        input [7:0] got, exp;
        begin
            checks = checks + 1;
            if (!ok) begin
                errors    = errors + 1;
                tc_errors = tc_errors + 1;
                $display("  MISMATCH t=%0t %0s: got %0d, expected %0d", $time, name, got, exp);
            end
        end
    endtask

    task COMPARE;
        begin
            forever begin
                @(posedge clk);
                if (!ncs && reset) checking = 1'b1;
                #1;

                if (checking) begin
                    if (verbose)
                        $display("  t=%0t cout=%0d dir=%b err=%b ec=%b", $time, cout, dir, err, ec);

                    CHECK(cout === r_cout, "cout", cout, r_cout);
                    CHECK(dir  === r_dir,  "dir",  dir,  r_dir);
                    CHECK(err  === r_err,  "err",  err,  r_err);
                    CHECK(ec   === r_ec,   "ec",   ec,   r_ec);

                    CHECK(DUT.preload_reg    === plr, "PLR", DUT.preload_reg,    plr);
                    CHECK(DUT.upperlimit_reg === ulr, "ULR", DUT.upperlimit_reg, ulr);
                    CHECK(DUT.lowerlimit_reg === llr, "LLR", DUT.lowerlimit_reg, llr);
                    CHECK(DUT.cyclecount_reg === ccr, "CCR", DUT.cyclecount_reg, ccr);

                    if (rd_en_ref && !reset)
                        CHECK(din === din_read, "din", din, din_read);
                end
            end
        end
    endtask


    // =========================================================================
    // HELPER TASKS
    // =========================================================================

    task NCS;
        begin
            @(negedge clk) ncs = 1'b1;
            @(negedge clk) ncs = 1'b0;
        end
    endtask

    task RESET;
        begin
            @(negedge clk) reset = 1'b1;
            @(negedge clk) reset = 1'b0;
        end
    endtask

    task WRITE;
        input [7:0] data;
        input r1, r0;
        begin
            @(negedge clk) nwr = 0; nrd = 1; a1 = r1; a0 = r0;
                           tb_drv_oe = 1'b1; tb_data_out = data;
        end
    endtask

    task READ;
        input r1, r0;
        begin
            @(negedge clk) nwr = 1; nrd = 0; a1 = r1; a0 = r0; tb_drv_oe = 1'b0;
        end
    endtask

    task START_PULSE;
        begin
            @(negedge clk) start = 1'b0;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b0;

            r_start_pulse = 1'b1;

            @(negedge clk) start = 1'b1;
            r_start_pulse = 1'b0;
        end
    endtask


    // =========================================================================
    // 29 INDIVIDUAL TEST TASKS
    // -------------------------------------------------------------------------
    // Each one is self-contained: NCS/RESET bring-up, register programming,
    // start pulse (where relevant), then enough clocks to observe the result.
    // RUN adds a few more clocks so the final ec pulse and hold are checked.
    // =========================================================================

    task TC_1_RESET_CHECK;
        begin
            NCS;
            RESET;
            repeat (3) @(posedge clk);
        end
    endtask

    task TC_2_WRITE_PLR;
        begin
            NCS;
            RESET;
            WRITE(8'd10, 1'b0, 1'b0);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
        end
    endtask

    task TC_3_WRITE_ULR;
        begin
            NCS;
            RESET;
            WRITE(8'd15, 1'b0, 1'b1);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
        end
    endtask

    task TC_4_WRITE_LLR;
        begin
            NCS;
            RESET;
            WRITE(8'd5, 1'b1, 1'b0);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
        end
    endtask

    task TC_5_WRITE_CCR;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
        end
    endtask

    task TC_6_NCS_CHECK;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd3, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);

            @(negedge clk) ncs = 1'b1;
            repeat (5) @(posedge clk);
            @(negedge clk) ncs = 1'b0;

            // enough clocks after resume to confirm counting continues
            // correctly from the held value - doesn't need to run all
            // 3 cycles to completion, that's not what this test checks
            repeat (8) @(posedge clk);
        end
    endtask

    task TC_7_READ_PLR;
        begin
            NCS;
            RESET;
            WRITE(8'd10, 1'b0, 1'b0);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
            READ(1'b0, 1'b0);
            repeat (2) @(posedge clk);
            @(negedge clk) nrd = 1'b1;
        end
    endtask

    task TC_8_READ_ULR;
        begin
            NCS;
            RESET;
            WRITE(8'd15, 1'b0, 1'b1);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
            READ(1'b0, 1'b1);
            repeat (2) @(posedge clk);
            @(negedge clk) nrd = 1'b1;
        end
    endtask

    task TC_9_READ_LLR;
        begin
            NCS;
            RESET;
            WRITE(8'd5, 1'b1, 1'b0);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
            READ(1'b1, 1'b0);
            repeat (2) @(posedge clk);
            @(negedge clk) nrd = 1'b1;
        end
    endtask

    task TC_10_READ_CCR;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            @(posedge clk);
            READ(1'b1, 1'b1);
            repeat (2) @(posedge clk);
            @(negedge clk) nrd = 1'b1;
        end
    endtask

    task TC_11_START_DETECT;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd3, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (15) @(posedge clk);
        end
    endtask

    task TC_12_START_NOT_DETECT;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd3, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;

            @(negedge clk) start = 1'b0;
            @(negedge clk) start = 1'b0;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b0;
            @(negedge clk) start = 1'b1;
            @(negedge clk) start = 1'b1;

            repeat (5) @(posedge clk);
        end
    endtask

    task TC_13_PLR_ERROR_CHECK;
        begin
            NCS;
            RESET;
            WRITE(8'd1,  1'b1, 1'b0);
            WRITE(8'd10, 1'b0, 1'b1);
            WRITE(8'd5,  1'b0, 1'b0);
            WRITE(8'd1,  1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (15) @(posedge clk);
        end
    endtask

    task TC_14_PLR_LT_LLR;
        begin
            NCS;
            RESET;
            WRITE(8'd10, 1'b1, 1'b0);
            WRITE(8'd20, 1'b0, 1'b1);
            WRITE(8'd4,  1'b0, 1'b0);
            WRITE(8'd1,  1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);
        end
    endtask

    task TC_15_PLR_GT_ULR;
        begin
            NCS;
            RESET;
            WRITE(8'd5,  1'b1, 1'b0);
            WRITE(8'd20, 1'b0, 1'b1);
            WRITE(8'd25, 1'b0, 1'b0);
            WRITE(8'd1,  1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);
        end
    endtask

    task TC_16_COUNT_1_CYCLE;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd3, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);
        end
    endtask

    task TC_17_COUNT_END_CYCLE;
        begin
            TC_16_COUNT_1_CYCLE;   // same stimulus, this checkpoint is the ec pulse at the tail end
        end
    endtask

    task TC_18_UP_COUNT_DIR;
        begin
            NCS;
            RESET;
            WRITE(8'd3, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (8) @(posedge clk);
        end
    endtask

    task TC_19_DOWN_COUNT_DIR;
        begin
            TC_18_UP_COUNT_DIR;   // same stimulus, checks the dir=0 segment within it
        end
    endtask

    task TC_20_COUNT_MULTICYCLE;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd3, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd2, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (9) @(posedge clk);
        end
    endtask

    task TC_21_COUNT_STOP;
        begin
            TC_20_COUNT_MULTICYCLE;   // same stimulus, checks the hold-after-ec tail end
        end
    endtask

    task TC_22_CYCLE_COUNT_ZERO;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd3, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd0, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (2) @(posedge clk);
        end
    endtask

    task TC_23_RESET_DURING_COUNT;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd3, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);

            RESET;
            repeat (3) @(posedge clk);
        end
    endtask

    task TC_24_START_WHILE_RUNNING;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd3, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (5) @(posedge clk);

            START_PULSE;   // 2nd start - should be ignored, counter keeps going

            repeat (20) @(posedge clk);
        end
    endtask

    task TC_25_ALL_LIMITS_EQUAL;
        begin
            NCS;
            RESET;
            WRITE(8'd5, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd5, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (3) @(posedge clk);
        end
    endtask

    task TC_26_PLR_EQ_LLR;
        begin
            NCS;
            RESET;
            WRITE(8'd3, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd3, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (6) @(posedge clk);
        end
    endtask

    task TC_27_PLR_EQ_ULR;
        begin
            NCS;
            RESET;
            WRITE(8'd5, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (9) @(posedge clk);
        end
    endtask

    task TC_28_WRITE_DURING_COUNT;
        begin
            NCS;
            RESET;
            WRITE(8'd2, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd1, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (2) @(posedge clk);

            WRITE(8'd3, 1'b0, 1'b1);   // lower ULR mid up-count
            @(negedge clk) nwr = 1'b1;

            // cout is already past the new ULR=3, so it climbs to 255, wraps
            // to 0 and only then turns around at 3. Run until ec.
            repeat (270) @(posedge clk);
        end
    endtask

    // PLR = ULR over two cycles: cout must not step past ULR at the roll-over
    task TC_29_PLR_EQ_ULR_2CYCLE;
        begin
            NCS;
            RESET;
            WRITE(8'd5, 1'b0, 1'b0);
            WRITE(8'd5, 1'b0, 1'b1);
            WRITE(8'd1, 1'b1, 1'b0);
            WRITE(8'd2, 1'b1, 1'b1);
            @(negedge clk) nwr = 1'b1;
            repeat (2) @(posedge clk);

            START_PULSE;
            repeat (19) @(posedge clk);
        end
    endtask


    // =========================================================================
    // TASK : RUN  -  run test n and report its result
    // =========================================================================

    task RUN;
        input integer n;
        begin
            tc_errors = 0;
            case (n)
                 1: TC_1_RESET_CHECK;
                 2: TC_2_WRITE_PLR;
                 3: TC_3_WRITE_ULR;
                 4: TC_4_WRITE_LLR;
                 5: TC_5_WRITE_CCR;
                 6: TC_6_NCS_CHECK;
                 7: TC_7_READ_PLR;
                 8: TC_8_READ_ULR;
                 9: TC_9_READ_LLR;
                10: TC_10_READ_CCR;
                11: TC_11_START_DETECT;
                12: TC_12_START_NOT_DETECT;
                13: TC_13_PLR_ERROR_CHECK;
                14: TC_14_PLR_LT_LLR;
                15: TC_15_PLR_GT_ULR;
                16: TC_16_COUNT_1_CYCLE;
                17: TC_17_COUNT_END_CYCLE;
                18: TC_18_UP_COUNT_DIR;
                19: TC_19_DOWN_COUNT_DIR;
                20: TC_20_COUNT_MULTICYCLE;
                21: TC_21_COUNT_STOP;
                22: TC_22_CYCLE_COUNT_ZERO;
                23: TC_23_RESET_DURING_COUNT;
                24: TC_24_START_WHILE_RUNNING;
                25: TC_25_ALL_LIMITS_EQUAL;
                26: TC_26_PLR_EQ_LLR;
                27: TC_27_PLR_EQ_ULR;
                28: TC_28_WRITE_DURING_COUNT;
                29: TC_29_PLR_EQ_ULR_2CYCLE;
                default: begin
                    $display("No such test: %0d (use 1 to 29)", n);
                    tc_errors = 1;
                end
            endcase
            repeat (4) @(posedge clk);
            #2;
            if (tc_errors == 0) $display("TC_%0d PASS", n);
            else begin
                $display("TC_%0d FAIL (%0d mismatches)", n, tc_errors);
                tc_fails = tc_fails + 1;
            end
        end
    endtask


    // =========================================================================
    // TASK : STIMULUS  -  all 29 tests, or one with +TC=<n>
    // =========================================================================

    integer tc;

    task STIMULUS;
        begin
            ncs = 1'b1; nwr = 1'b1; nrd = 1'b1;
            a1 = 1'b0; a0 = 1'b0;
            tb_drv_oe = 1'b0; tb_data_out = 8'h00;
            start = 1'b1;
            reset = 1'b1;
            r_start_pulse = 1'b0;

            if ($value$plusargs("TC=%d", tc)) RUN(tc);
            else for (tc = 1; tc <= 29; tc = tc + 1) RUN(tc);

            $display("----------------------------------------------------");
            $display("CHECKS=%0d  MISMATCHES=%0d  FAILED TESTS=%0d", checks, errors, tc_fails);
            if (tc_fails == 0) $display("RESULT: PASS");
            else               $display("RESULT: FAIL");
            $finish;
        end
    endtask


    // =========================================================================
    // TOP LEVEL
    // =========================================================================

    initial begin
        plr = 8'h00; ulr = 8'hFF; llr = 8'h00; ccr = 8'h00;
        checks = 0; errors = 0; tc_errors = 0; tc_fails = 0; checking = 1'b0;
        verbose = $test$plusargs("VERBOSE");

        if ($test$plusargs("DUMP")) begin
            $dumpfile("udc.vcd");
            $dumpvars(0, tb_udc_modified);
        end

        fork
            STIMULUS;
            LOGIC;
            COMPARE;
        join
    end

endmodule
