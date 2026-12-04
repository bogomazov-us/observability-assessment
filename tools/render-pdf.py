#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Render an HTML file to PDF with WeasyPrint, loading nothing the caller did not pass.

    render-pdf.py OUT.pdf IN.html [STYLE.css ...]

The HTML and the style sheets are read by this script and handed to WeasyPrint as text. Every
other resource the document asks for (an image, an SVG <image>, a style sheet, a font, a file:,
http: or data: URL) is refused: WeasyPrint gets no bytes from the file system or the network
through the document. When the document asked for anything, no PDF is left at OUT (an earlier
one is removed) and the exit is 1, with one line per URL, so a report cannot carry a file it
does not list. The PDF is written beside OUT and moved into place only on success, so a render
that fails leaves no partial file. Exit 2: usage, or
WeasyPrint cannot be imported. Used by tools/report-pdf.sh; tests: tools/tests/test_report_pdf.sh.
"""
import os
import sys
import tempfile


def main(argv):
    if len(argv) < 2:
        print(__doc__.strip().splitlines()[2].strip(), file=sys.stderr)
        return 2
    out, src, styles = argv[0], argv[1], argv[2:]
    try:
        import weasyprint
    except ImportError as e:
        print(f"render-pdf.py: cannot import weasyprint: {e}", file=sys.stderr)
        return 2
    import logging
    logging.getLogger("weasyprint").setLevel(logging.ERROR)
    asked = []

    def refuse(url, *args, **kwargs):
        asked.append(url)
        raise ValueError(f"render-pdf.py loads no resource: {url}")

    def text(path):
        with open(path, encoding="utf-8") as f:
            return f.read()

    # The PDF is written to a temporary file beside OUT and moved into place only when the
    # rendering completed and asked for nothing: a failed render leaves no partial OUT.
    fd, part = tempfile.mkstemp(prefix=".render-", suffix=".pdf", dir=os.path.dirname(os.path.abspath(out)))
    os.close(fd)
    try:
        css = [weasyprint.CSS(string=text(s), url_fetcher=refuse) for s in styles]
        # base_url is a name only: relative URLs resolve against it, and then reach refuse().
        html = weasyprint.HTML(string=text(src), base_url=os.path.abspath(src), url_fetcher=refuse)
        html.write_pdf(part, stylesheets=css)
        if not asked:
            os.replace(part, out)
    finally:
        if os.path.exists(part):
            os.remove(part)
    if asked:
        if os.path.exists(out):
            os.remove(out)
        for url in dict.fromkeys(asked):
            print(f"render-pdf.py: the document asks for a resource, and none is loaded: {url[:200]}",
                  file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
