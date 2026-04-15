addi x10, x0, 1024
addi x11, x0, 31
addi x5, x0, 0
bge x5, x11, 24
add x6, x5, x10
addi x7, x0, 1
sb x7, 0(x6)
addi x5, x5, 1
jal x0, -20
addi x7, x0, 0
sb x7, 0(x10)
sb x7, 1(x10)
addi x5, x0, 2
addi x30, x0, 6
bge x5, x30, 52
add x6, x5, x10
lbu x6, 0(x6)
beq x6, x0, 32
add x28, x5, x5
bge x28, x11, 24
add x29, x28, x10
beq x0, x0, 6
sb x7, 0(x29)
add x28, x28, x5
jal x0, -20
addi x5, x5, 1
jal x0, -48
addi x5, x0, 0
addi x8, x0, 0
bge x5, x11, 24
add x6, x5, x10
lbu x6, 0(x6)
add x8, x8, x6
addi x5, x5, 1
jal x0, -20
sw x8, 0(x0)
jal x0, 0