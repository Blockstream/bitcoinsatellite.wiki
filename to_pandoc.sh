#!/bin/bash

# Remove Markdown TOC and save as pdf with LaTeX TOC
TOCSTART="<!-- markdown-toc start - Don't edit this section. Run M-x markdown-toc-generate-toc again -->"
TOCEND="<!-- markdown-toc end -->"
sed "/$TOCSTART/,/$TOCEND/d" How-it-Works.md | \
	pandoc --number-sections --toc -o bitcoin-satellite.pdf \
		   -V title="How Bitcoin Satellite Works" \
		   -V colorlinks
