all:cookbook loop

cookbook:cookbook.rest rst2xetex.sty
	rst2xetex --latex-preamble="" --stylesheet=rst2xetex.sty $< > $@.tex
	xelatex $@.tex

loop:loops.rest rst2xetex.sty
	rst2xetex --latex-preamble="" --stylesheet=rst2xetex.sty $< > $@.tex
	xelatex $@.tex

clean:
	rm cookbook.log loop.log *.aux *.out *.tex *.toc
