#!/bin/sh
echo make pretty print ...
llvm-loop -pretty-print bt.A.opt3/bt.A.opt3.bc | grep cycle > bt.A.opt3/pretty-print.log
llvm-loop -pretty-print cgpop_db.opt3/cgpop_db.opt3.bc | grep cycle > cgpop_db.opt3/pretty-print.log
