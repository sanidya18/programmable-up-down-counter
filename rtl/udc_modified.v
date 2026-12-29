module udc_modified(

	output reg [7:0] cout,	//Output Signals
	output reg err,
	output reg dir,
	output reg ec,

	inout [7:0] din,        // Bi-directional shared bus

	input clk,             //Input Signals
	input ncs,
	input reset,
	input nwr,
	input nrd,
	input a0,a1,
	input start );

														//Intermediate Registers - To load values for count operation
	reg[7:0] preload_reg;
	reg[7:0] upperlimit_reg;
	reg[7:0] lowerlimit_reg;
	reg[7:0] cyclecount_reg;



//=====================================================================//
//                     WRITE AND READ OPERATION
//=====================================================================//

	wire wr_en,rd_en;               // Intermediate signals

	assign wr_en = ((~nwr) & (~ncs));
	assign rd_en = ((~ncs) & (~nrd) & nwr);


//--------------------------------------------------------------------//
//                         WRITE  
//--------------------------------------------------------------------//

	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) preload_reg <= 8'b0;
				else if(wr_en && (a1==1'b0)&&(a0==1'b0))	preload_reg <= din;
		end
	end

	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) upperlimit_reg <= 8'hFF;             
				else if(wr_en && (a1==1'b0)&&(a0==1'b1)) upperlimit_reg <= din;
		end
	end

	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) lowerlimit_reg <= 8'b0;
				else if(wr_en && (a1==1'b1)&&(a0==1'b0)) lowerlimit_reg <= din;
		end
	end

	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) cyclecount_reg <= 8'b0;
				else if(wr_en && (a1==1'b1)&&(a0==1'b1)) cyclecount_reg <= din;
		end
	end

//--------------------------------------------------------------------//


//--------------------------------------------------------------------//
//         READ OPERATION  
//--------------------------------------------------------------------//

	reg [7:0] din_reg;             // intermediate register used to mimic
																 // functionality of tristate buffer to enable feature
																 // of a Bi-Directional shared bus.

	always@(posedge clk)begin
		if(!ncs)begin
			case({a1,a0})
				2'b00: din_reg <= preload_reg;
				2'b01: din_reg <= upperlimit_reg;
				2'b10: din_reg <= lowerlimit_reg;
				2'b11: din_reg <= cyclecount_reg;
			endcase
		end
	end

	assign din = rd_en ? din_reg : 8'bz;    // rd_en already includes ncs & nrd & nwr
//------------------------------------------------------------------//

//============================================================================//


//===========================================================================//
//              START PULSE FSM - 010  
//===========================================================================//

 	reg[1:0] state_reg,state_next;         // state registers for huffman style of coding
	reg start_detected_raw;                // pulse detection signal (comb.)


	localparam 	S0 =2'd0,
							S1 = 2'd1,
							S2 = 2'd2;

// Present state logic 
	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) state_reg <= S0;
				else state_reg <= state_next;
		end
	end
//Next state Logic
	always@(*)begin
		state_next = state_reg;

		case(state_reg)
			S0: begin
						if(start ==  1'b0) state_next = S1;
							else state_next = S0;
					end
			S1: begin
						if(start == 1'b1) state_next = S2;
							else state_next = S1;
					end
			S2: begin
						if(start == 1'b0) state_next = S1;
							else state_next = S0;
					end
			default: state_next = S0;
		endcase
	end
//output logic   
	always@(*)begin
		start_detected_raw = 1'b0;
		if(state_reg == 2'd2 && start == 1'b0)
			start_detected_raw = 1'b1;
	end

	// checks with enable, as frozen fsm should not generate a start pulse
	wire start_detected = start_detected_raw && !ncs;
//===================================================================//



//============================================================//
//     ERROR GENERATION  
//============================================================//

	always@(posedge clk)begin
		if(!ncs)begin
			if(reset) err <= 1'b0;
				else if (start_detected)begin
					if(preload_reg < lowerlimit_reg ) err <= 1'b1;
						else if ( preload_reg > upperlimit_reg ) err <= 1'b1;
							 else err <= 1'b0;
				end
		end
	end

//=============================================================//



//================================================================//
//                        COUNTING FSM
//================================================================//

	reg [1:0] state_reg_count, state_next_count;      // state registers for huffman style of coding
	reg [7:0] cycle;
	reg [7:0] count_next;
	reg dir_next;
	reg ec_next;
	reg [7:0] cycle_next;


	localparam IDLE = 2'd0,
							UPCOUNT1 = 2'd1,
							DOWNCOUNT = 2'd2,
							UPCOUNT2 = 2'd3;

//------------------------------------------------------------------//
//				NEXT STATE LOGIC
//------------------------------------------------------------------//
	always@(*)begin
		// default: hold everything
		state_next_count = state_reg_count;
		count_next        = cout;
		dir_next          = dir;
		ec_next           = 1'b0;           
		cycle_next        = cycle;

		if(start_detected && (state_reg_count == IDLE))begin
			if(preload_reg < lowerlimit_reg || preload_reg > upperlimit_reg)begin
				state_next_count = IDLE;
			end
			else if(cyclecount_reg == 8'd0)begin
				count_next  = 8'd0;
				ec_next     = 1'b1;
				state_next_count = IDLE;
				cycle_next  = 8'd0;
			end
			else begin
				count_next  = preload_reg;
				dir_next    = 1'b1;
				cycle_next  = 8'd0;
				state_next_count = UPCOUNT1;
			end
		end
		else begin
			case(state_reg_count)

				IDLE: begin
					// waiting for start_detected
				end

				UPCOUNT1: begin
					dir_next = 1'b1;
					if(cout == upperlimit_reg)begin
						state_next_count = DOWNCOUNT;
						dir_next = 1'b0;
						// GUARD: only step down if the next target
						// (lowerlimit_reg) isn't the value we're
						// already sitting on. Never fires on a normal
						// run where ULR != LLR - only matters when
						// they happen to be equal.
						if(cout != lowerlimit_reg)
							count_next = cout - 8'd1;
					end
					else begin
						count_next = cout + 8'd1;
					end
				end

				DOWNCOUNT: begin
					dir_next = 1'b0;
					if(cout == lowerlimit_reg)begin
						state_next_count = UPCOUNT2;
						dir_next = 1'b1;
						// GUARD: same idea - only step up if the next
						// target (preload_reg) differs from where we
						// already are.
						if(cout != preload_reg)
							count_next = cout + 8'd1;
					end
					else begin
						count_next = cout - 8'd1;
					end
				end

				UPCOUNT2: begin
					dir_next = 1'b1;
					if(cout == preload_reg) begin
						if((cycle + 8'd1) == cyclecount_reg)begin
							state_next_count = IDLE;
							ec_next = 1'b1;
						end
						else begin
							cycle_next = cycle + 8'd1;
							state_next_count = UPCOUNT1;
							// GUARD: starting the next cycle's up-count
							// immediately, same clock, unless we're
							// already sitting on upperlimit_reg (i.e.
							// ULR == PLR case).
							if(cout != upperlimit_reg)
								count_next = cout + 8'd1;
						end
					end
					else begin
						count_next = cout + 8'd1;
					end
				end

				default: state_next_count = IDLE;
			endcase
		end
	end

//------------------------------------------------------------------//
//		PRESENT STATE
//------------------------------------------------------------------//
	always@(posedge clk) begin
		if(!ncs) begin
			if(reset)begin
				cout <= 8'd0;
				dir <= 1'b0;
				ec <= 1'b0;
				cycle <= 8'd0;
				state_reg_count <= IDLE;
			end
			else begin
				cout <= count_next;
				dir <= dir_next;
				ec <= ec_next;
				cycle <= cycle_next;
				state_reg_count <= state_next_count;
			end
		end
	end
endmodule