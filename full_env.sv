interface intf;
    logic clk, we, rst;
    logic [3:0] address;
    logic [31:0] write_data;
    logic [31:0] read_data;
    logic valid_out;

    clocking mon_cb @(posedge clk);
        input read_data;
        input valid_out;
    endclocking

    clocking drv_cb @(posedge clk);
        output clk, we, rst;
        output address;
        output write_data;
    endclocking
endinterface

package pack1;
    import uvm_pkg::*;
    `include "uvm_macros.svh";

    class my_sequence_item extends uvm_sequence_item;
        `uvm_object_utils(my_sequence_item)

        logic rst;
        logic we;
        rand logic [3:0] address;
        rand logic [31:0] write_data;
        logic [31:0] read_data;
        logic valid_out;

        constraint c_addr { address inside {[0:15]}; }
        constraint c_write_data { write_data inside {[0:2 ** 32 - 1]}; }

        function new(string name = "my_sequence_item");
            super.new(name);
        endfunction

        function print(string s);
            $display("%s", s);
        endfunction
    endclass

    class my_sequence extends uvm_sequence;
        `uvm_object_utils(my_sequence)

        my_sequence_item seq_1;

        function new(string name = "my_sequence");
            super.new(name);
        endfunction

        task pre_body;
            seq_1 = my_sequence_item::type_id::create("seq_1");
        endtask

        task body;
            int address_to_read_from = 2;
            repeat (50) begin
                seq_1 = my_sequence_item::type_id::create("seq_1");
                // Setup Write
                start_item(seq_1);
                seq_1.randomize();
                address_to_read_from = seq_1.address;
                seq_1.rst = 0;
                seq_1.we = 1;
                finish_item(seq_1);

                seq_1 = my_sequence_item::type_id::create("seq_1");
                // Setup Read
                start_item(seq_1);
                seq_1.address = address_to_read_from;
                seq_1.rst = 0;
                seq_1.we = 0;
                seq_1.write_data = 0;
                finish_item(seq_1);
            end
        endtask
    endclass

    class my_driver extends uvm_driver #(my_sequence_item);
        `uvm_component_utils(my_driver)

        my_sequence_item sequence_item_instance;
        local virtual intf in1;

        task drive(my_sequence_item new_sqn_item);
            in1.drv_cb.we <= new_sqn_item.we;
            in1.drv_cb.address <= new_sqn_item.address;
            in1.drv_cb.rst <= new_sqn_item.rst;
            in1.drv_cb.write_data <= new_sqn_item.write_data;
        endtask

        function new(string name = "my_driver", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sequence_item_instance = my_sequence_item::type_id::create("sequence item");
            
            uvm_config_db#(virtual intf)::get(this, "", "my_vif", in1);

            $display("Driver Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Driver Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            forever begin
                seq_item_port.get_next_item(sequence_item_instance);
                repeat (2) @(in1.drv_cb);
                drive(sequence_item_instance);
                seq_item_port.item_done();
            end
            super.run_phase(phase);
        endtask

    endclass

    class my_monitor extends uvm_monitor;
        `uvm_component_utils(my_monitor)

        my_sequence_item sequence_item_instance;
        local virtual intf in1;
        uvm_analysis_port #(my_sequence_item) my_analysis_port;

        task monitor();
            sequence_item_instance.we = in1.we;
            sequence_item_instance.address = in1.address;
            sequence_item_instance.write_data = in1.write_data;
            sequence_item_instance.read_data = in1.mon_cb.read_data;
            sequence_item_instance.valid_out = in1.mon_cb.valid_out;
        endtask

        function new(string name = "my_monitor", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sequence_item_instance = my_sequence_item::type_id::create("sequence item");
            
            uvm_config_db#(virtual intf)::get(this, "", "my_vif", in1);

            my_analysis_port = new("my_analysis_port", this);

            $display("Monitor Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Monitor Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            forever begin
                repeat (2) @(in1.mon_cb);
                // @(in1.mon_cb);
                monitor();
                my_analysis_port.write(sequence_item_instance);
            end
            super.run_phase(phase);
        endtask

    endclass

    class my_scoreboard extends uvm_scoreboard;
        `uvm_component_utils(my_scoreboard)

        my_sequence_item sequence_item_instance;
        uvm_analysis_imp #(my_sequence_item, my_scoreboard) my_analysis_imp;

        bit [31:0] golden_reference [int];

        function new(string name = "my_scoreboard", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sequence_item_instance = my_sequence_item::type_id::create("sequence item");

            my_analysis_imp = new("my_analysis_imp", this);

            $display("Scoreboard Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Scoreboard Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);
        endtask

        virtual task write(my_sequence_item sqn_item);
            if (sqn_item.we == 1) begin
                golden_reference[sqn_item.address] = sqn_item.write_data;
                $display("Detected WRITE at address %d. With value %d", sqn_item.address, sqn_item.write_data);
            end 
            else if (sqn_item.valid_out == 1) begin
                if (!golden_reference.exists(sqn_item.address)) begin
                    $display("Golden reference did not contain data");
                end 
                else begin
                    if (golden_reference[sqn_item.address] == sqn_item.read_data) begin
                        $display("Check passed, read from address %d, read_out = %d", sqn_item.address, sqn_item.read_data);
                    end else begin
                        $display("Check Failed, read from address %d, read_out = %d, expected %d", sqn_item.address, sqn_item.read_data, golden_reference[sqn_item.address]);
                    end
                end
            end
        endtask

    endclass

    class my_sequencer extends uvm_sequencer #(my_sequence_item);
        `uvm_component_utils(my_sequencer)

        my_sequence_item sequence_item_instance;

        function new(string name = "my_sequencer", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sequence_item_instance = my_sequence_item::type_id::create("sequence item");
            $display("Sequencer Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Sequencer Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);
        endtask

    endclass

    class my_subscriber extends uvm_subscriber #(my_sequence_item);
        `uvm_component_utils(my_subscriber)

        my_sequence_item sequence_item_instance;

        covergroup cover_1;

            we: coverpoint sequence_item_instance.we {
                bins write = {1};
                bins read = {0};
            }

            addr: coverpoint sequence_item_instance.address {
                bins address[] = {[0:$]};
            }

            weCrossAddr: cross we, addr;

        endgroup

        function new(string name = "my_subscriber", uvm_component parent = null);
            super.new(name, parent);
            cover_1 = new();
        endfunction

        function void write (my_sequence_item t);
            sequence_item_instance = t;
            cover_1.sample();
        endfunction
        
        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            sequence_item_instance = my_sequence_item::type_id::create("sequence item");
            $display("Subscriber Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Subscriber Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);
        endtask

        function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("COVERAGE", $sformatf("Coverage: %0.2f%%", cover_1.get_inst_coverage()), UVM_NONE)
        endfunction

    endclass

    class my_agent extends uvm_agent;
        `uvm_component_utils(my_agent)

        my_driver driver_instance;
        my_monitor monitor_instance;
        my_sequencer sequencer_instance;
        local virtual intf in1;

        function new(string name = "my_agent", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            driver_instance = my_driver::type_id::create("driver", this);
            monitor_instance = my_monitor::type_id::create("monitor", this);
            sequencer_instance = my_sequencer::type_id::create("sequencer", this);

            uvm_config_db#(virtual intf)::get(this, "", "my_vif", in1);
            uvm_config_db#(virtual intf)::set(this, "driver", "my_vif", in1);
            uvm_config_db#(virtual intf)::set(this, "monitor", "my_vif", in1);

            $display("Agent Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            driver_instance.seq_item_port.connect(sequencer_instance.seq_item_export);
            $display("Agent Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);
        endtask

    endclass

        class my_env extends uvm_env;
        `uvm_component_utils(my_env)

        my_agent agent_instance;
        my_subscriber subscriber_instance;
        my_scoreboard scoreboard_instance;
        local virtual intf in1;

        function new(string name = "my_env", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);
            agent_instance = my_agent::type_id::create("agent", this);
            subscriber_instance = my_subscriber::type_id::create("subscriber", this);
            scoreboard_instance = my_scoreboard::type_id::create("scoreboard", this);

            uvm_config_db#(virtual intf)::get(this, "", "my_vif", in1);
            uvm_config_db#(virtual intf)::set(this, "agent", "my_vif", in1);

            $display("Env Build Phase-----------");
        endfunction

        function void connect_phase (uvm_phase phase);
            agent_instance.monitor_instance.my_analysis_port.connect(scoreboard_instance.my_analysis_imp);
            agent_instance.monitor_instance.my_analysis_port.connect(subscriber_instance.analysis_export);
            super.connect_phase(phase);
            $display("Env Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);
        endtask

    endclass

    class my_test extends uvm_test;
        `uvm_component_utils(my_test)

        my_env env_instance;
        local virtual intf in1;
        my_sequence seq_1;

        function new(string name = "my_test", uvm_component parent = null);
            super.new(name, parent);
        endfunction

        function void build_phase (uvm_phase phase);
            super.build_phase(phase);

            env_instance = my_env::type_id::create("env", this);
            uvm_top.print_topology();

            uvm_config_db#(virtual intf)::get(this, "", "my_vif", in1);
            uvm_config_db#(virtual intf)::set(this, "env", "my_vif", in1);
            
            seq_1 = my_sequence::type_id::create("seq_1");

            $display("Test Build Phase-----------");

        endfunction

        function void connect_phase (uvm_phase phase);
            super.connect_phase(phase);
            $display("Test Connect Phase-----------");
        endfunction

        task run_phase (uvm_phase phase);
            super.run_phase(phase);

            phase.raise_objection(this);

            $display("Sequence 1 started.");
            seq_1.start(env_instance.agent_instance.sequencer_instance);

            phase.drop_objection(this);
        endtask

    endclass
endpackage

module top;

    import uvm_pkg::*;
    import pack1::*;
    intf in1();

    memory_16x32 DUT (
        .clk(in1.clk),
        .we(in1.we),
        .rst(in1.rst),
        .address(in1.address),
        .write_data(in1.write_data),
        .read_data(in1.read_data),
        .valid_out(in1.valid_out)
    );

    initial begin
        in1.clk = 0;
        forever #5 in1.clk = ~in1.clk;
    end

    initial begin
        uvm_config_db#(virtual intf)::set(null, "uvm_test_top", "my_vif", in1);
        run_test("my_test");
    end

endmodule

module memory_16x32(
    input clk, we, rst,
    input [3:0] address,
    input [31:0] write_data,
    output reg [31:0] read_data,
    output reg valid_out
);

reg [31:0] memory [0:15];

integer i;

always @(posedge clk) begin
    valid_out <= ~we && ~rst;
    if(rst) begin
        for (i = 0; i < 16; i = i + 1) memory[i] <= 32'd0;
        read_data <= 32'd0;
    end else if(we) begin
       memory[address] <= write_data; 
    end else begin
        read_data <= memory[address];
    end
end

endmodule
