# Build all lecture decks. Requires a TeX Live with beamer (Warsaw theme),
# listings, booktabs, and tikz -- all standard in texlive-full or the
# Debian/Ubuntu texlive + texlive-latex-extra + texlive-pictures set.

TEXS := $(wildcard l*.tex)
PDFS := $(TEXS:.tex=.pdf)

all: $(PDFS)

# Two passes: Warsaw's headline navigation needs the .toc/.nav from pass one.
%.pdf: %.tex common/preamble.tex
	pdflatex -interaction=nonstopmode -halt-on-error $<
	pdflatex -interaction=nonstopmode -halt-on-error $<

clean:
	rm -f *.aux *.log *.nav *.out *.snm *.toc *.vrb

distclean: clean
	rm -f $(PDFS)

.PHONY: all clean distclean
