v {xschem version=3.4.8RC file_version=1.3}
G {}
K {}
V {}
S {}
F {}
E {}
N 80 100 180 100 {lab=VGND}
N 180 20 180 100 {lab=VGND}
N 180 20 200 20 {lab=VGND}
N 80 -140 160 -140 {lab=VDPWR}
N 160 -140 160 -40 {lab=VDPWR}
N 160 -40 200 -40 {lab=VDPWR}
N 70 -20 200 -20 {lab=ctrl}
N 80 -180 180 -180 {lab=VAPWR}
N 180 -180 180 -60 {lab=VAPWR}
N 180 -60 200 -60 {lab=VAPWR}
N 500 -40 580 -40 {lab=tgon_p}
N 500 0 580 0 {lab=tgon_n}
N 760 10 760 40 {lab=mod}
N 760 40 940 40 {lab=mod}
N 940 10 940 40 {lab=mod}
N 850 40 850 100 {lab=mod}
N 850 100 880 100 {lab=mod}
N 760 -80 760 -50 {lab=bus}
N 760 -80 940 -80 {lab=bus}
N 940 -80 940 -50 {lab=bus}
N 850 -140 850 -80 {lab=bus}
N 850 -140 880 -140 {lab=bus}
N 680 -20 720 -20 {lab=tgon_p}
N 980 -20 1020 -20 {lab=tgon_n}
C {devices/title.sym} 170 190 0 0 {name=l1 author="MOSbius IHP CMOS5L"}
C {devices/ipin.sym} 70 -20 0 0 {name=p4 lab=ctrl sim_pinnumber=4}
C {devices/iopin.sym} 80 -140 0 1 {name=p2 lab=VDPWR sim_pinnumber=2}
C {devices/iopin.sym} 80 100 0 1 {name=p1 lab=VGND sim_pinnumber=1}
C {devices/iopin.sym} 880 100 0 0 {name=p3 lab=mod sim_pinnumber=5}
C {devices/iopin.sym} 80 -180 0 1 {name=p5 lab=VAPWR sim_pinnumber=3}
C {devices/iopin.sym} 880 -140 0 0 {name=p6 lab=bus sim_pinnumber=6}
C {lv2hv.sym} 350 -20 0 0 {name=x1}
C {devices/lab_wire.sym} 580 -40 0 0 {name=p7 sig_type=std_logic lab=tgon_p}
C {devices/lab_wire.sym} 580 0 0 0 {name=p8 sig_type=std_logic lab=tgon_n}
C {devices/lab_wire.sym} 680 -20 0 0 {name=p9 sig_type=std_logic lab=tgon_p}
C {devices/lab_wire.sym} 1020 -20 0 1 {name=p10 sig_type=std_logic lab=tgon_n}
C {sg13cmos5l_pr/sg13_hv_pmos.sym} 960 -20 0 1 {name=M1
l=0.40u
w=60u
ng=8
m=1
mm_ok=1
model=sg13_hv_pmos
spiceprefix=X
}
C {devices/lab_pin.sym} 940 -20 0 1 {name=pb1 sig_type=std_logic lab=VAPWR}
C {sg13cmos5l_pr/sg13_hv_nmos.sym} 740 -20 0 0 {name=M2
l=0.45u
w=24u
ng=4
m=1
mm_ok=1
model=sg13_hv_nmos
spiceprefix=X
}
C {devices/lab_pin.sym} 760 -20 0 0 {name=pb2 sig_type=std_logic lab=VGND}
