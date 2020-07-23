#!/bin/bash

# Remove Markdown TOC and save as pdf with LaTeX TOC
TOCSTART="<!-- markdown-toc start - Don't edit this section. Run M-x markdown-toc-generate-toc again -->"
TOCEND="<!-- markdown-toc end -->"
PTOCSTART="<!-- pdf start -->"
PTOCEND="<!-- pdf end -->"

sed "/$TOCSTART/,/$TOCEND/d" Home.md > tmp.md
sed -i '.bak' "/$PTOCSTART/,/$PTOCEND/d" tmp.md

pandoc tmp.md --number-sections --toc -o doc/bitcoin-satellite.pdf \
	   -V title="How Bitcoin Satellite Works" \
	   -V colorlinks

rm tmp.md
