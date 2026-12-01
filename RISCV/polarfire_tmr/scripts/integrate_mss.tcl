# Overlay for pinned f09b6e0... Discovery reference. Preserve its Linux platform.
set tmro_source [file normalize [file join [pwd] tmro_sources platform]]
foreach name {tmro_apb_router tmro_mss_lab_component} {
 create_hdl_core -file [file join $tmro_source ${name}.sv] -module $name -library work -package {}
}
foreach {bus prefix role} {S s mirroredMaster M m master L l master} {
 set mapping {}
 foreach {logical suffix} {PADDR paddr PSELx psel PENABLE penable PWRITE pwrite PWDATA pwdata PRDATA prdata PREADY pready PSLVERR pslverr} {
  lappend mapping "${logical}:${prefix}_${suffix}"
 }
 hdl_core_add_bif -hdl_core_name tmro_apb_router -bif_definition "APB:AMBA:AMBA2:$role" -bif_name $bus -signal_map $mapping
}
set mapping {}
foreach {logical suffix} {PADDR paddr PSELx psel PENABLE penable PWRITE pwrite PWDATA pwdata PRDATA prdata PREADY pready PSLVERR pslverr} {
 lappend mapping "${logical}:${suffix}"
}
hdl_core_add_bif -hdl_core_name tmro_mss_lab_component -bif_definition {APB:AMBA:AMBA2:mirroredMaster} -bif_name APB -signal_map $mapping
set sd_name MPFS_DISCOVERY_KIT
open_smartdesign -sd_name $sd_name
sd_disconnect_pins -sd_name $sd_name -pin_names {FIC_3_PERIPHERALS_0:APB_MMASTER MSS_WRAPPER_0:FIC_3_APB_INITIATOR}
sd_instantiate_hdl_core -sd_name $sd_name -hdl_core_name tmro_apb_router -instance_name TMRO_APB_ROUTER
sd_instantiate_hdl_core -sd_name $sd_name -hdl_core_name tmro_mss_lab_component -instance_name TMRO_LAB
sd_connect_pins -sd_name $sd_name -pin_names {MSS_WRAPPER_0:FIC_3_APB_INITIATOR TMRO_APB_ROUTER:S}
sd_connect_pins -sd_name $sd_name -pin_names {TMRO_APB_ROUTER:M FIC_3_PERIPHERALS_0:APB_MMASTER}
sd_connect_pins -sd_name $sd_name -pin_names {TMRO_APB_ROUTER:L TMRO_LAB:APB}
sd_connect_pins -sd_name $sd_name -pin_names {CLOCKS_AND_RESETS_0:FIC_3_CLK TMRO_LAB:pclk}
sd_connect_pins -sd_name $sd_name -pin_names {CLOCKS_AND_RESETS_0:RESETN_FIC_3_CLK TMRO_LAB:reset_n}
sd_connect_pins -sd_name $sd_name -pin_names {REF_CLK_50MHz TMRO_LAB:clk_50mhz}
sd_mark_pins_unused -sd_name $sd_name -pin_names {TMRO_LAB:irq}
save_smartdesign -sd_name $sd_name
generate_component -component_name $sd_name
set_root -module MPFS_DISCOVERY_KIT::work

# Refresh generated top-level HDL before SDC validation and synthesis file lists.
build_design_hierarchy
