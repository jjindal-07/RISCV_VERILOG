# RV32I test program
# Computes sum = 1+2+3+4+5

.equ LIMIT, 6

    addi  x1, x0, 0       # sum = 0
    addi  x2, x0, 1       # i = 1
    addi  x3, x0, LIMIT   # limit

loop:
    add   x1, x1, x2      # sum += i
    addi  x2, x2, 1       # i++
    blt   x2, x3, loop    # if i < limit goto loop

    sw    x1, 0(x0)        # store result
halt:
    j     halt             # infinite loop
