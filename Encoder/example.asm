ADDI x1, x0, 48
ADDI x2, x0, 36
BEQ  x1, x2, +20
BLT  x1, x2, +12
SUB  x1, x1, x2
JAL  x0, -12
SUB  x2, x2, x1
JAL  x0, -20
LUI  x5, 1
SW   x1, 0(x5)
JAL  x0, 0