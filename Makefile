all:cookbook loop

cookbook:cookbook.rst rst2xetex.sty
	rst2xetex --latex-preamble="" --stylesheet=rst2xetex.sty $< > $@.tex
	xelatex $@.tex

loop:loops.rst rst2xetex.sty
	rst2xetex --latex-preamble="" --stylesheet=rst2xetex.sty $@ > $@.tex
	xelatex $@.tex

clean:
	rm *.log *.aux *.out
