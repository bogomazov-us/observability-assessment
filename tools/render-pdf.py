#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
"""Render an HTML file to PDF with WeasyPrint, loading nothing the caller did not pass.

    render-pdf.py OUT.pdf IN.html [STYLE.css ...]

The HTML and the style sheets are read by this script and handed to WeasyPrint as text. An
image written into the source itself, a data: URL of type image/png, image/jpeg, image/gif,
image/webp or image/svg+xml, base64 or plain, up to 5 MB decoded, is decoded here: its bytes are
part of the listed text. Every other resource the document asks for (an image file, an SVG
<image> of a file, a style sheet, a font, a file:, http: or any other data: URL, and anything an
embedded SVG asks for) is refused: WeasyPrint gets no bytes from the file system or the network
through the document. When the document asked for anything refused, the exit is 1, with one line
per URL, so a report cannot carry a file it does not list. The PDF is written beside OUT and moved
into place only on success, with the mode a new file gets under the umask. Once the temporary
file is created, a failure while reading, rendering or publishing, a refused resource or an
exception (exit 1), leaves no PDF at OUT, an earlier one included, and no partial file, as far
as the file system lets it be removed. A failure before that, such as the temporary file not
being created in OUT's folder, leaves OUT as it was; a removal that fails is an error of its
own. Exit 2: usage, or WeasyPrint cannot be imported. Used by tools/report-pdf.sh; tests: tools/tests/test_report_pdf.sh.
"""
import base64
import os
import re
import sys
import tempfile
import urllib.parse

DATA_IMAGE = re.compile(r"data:(image/(?:png|jpeg|gif|webp|svg\+xml))(;base64)?,(.*)", re.S | re.I)
DATA_IMAGE_MAX = 5 * 1024 * 1024


def data_image(url):
    """The bytes and type of an image written into the source as a data: URL, or None."""
    m = DATA_IMAGE.fullmatch(url)
    if not m:
        return None
    try:
        body = (base64.b64decode(m.group(3), validate=True) if m.group(2)
                else urllib.parse.unquote_to_bytes(m.group(3)))
    except ValueError:
        return None
    if len(body) > DATA_IMAGE_MAX:
        return None
    return {"string": body, "mime_type": m.group(1).lower()}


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
        image = data_image(url)
        if image is not None:
            return image
        asked.append(url)
        raise ValueError(f"render-pdf.py loads no resource: {url}")

    def text(path):
        with open(path, encoding="utf-8") as f:
            return f.read()

    # The PDF is written to a temporary file beside OUT and moved into place only when the
    # rendering completed and asked for nothing: a failed render leaves no partial OUT.
    # Once mkstemp has succeeded, any failure, a refused resource or an exception, leaves no PDF
    # at OUT: an earlier one is removed, so an old report is never taken for the one that
    # failed. A failure in mkstemp itself leaves OUT as it was. The PDF gets the mode a new file
    # gets under the umask, not mkstemp's 0600.
    fd, part = tempfile.mkstemp(prefix=".render-", suffix=".pdf", dir=os.path.dirname(os.path.abspath(out)))
    os.close(fd)
    umask = os.umask(0)
    os.umask(umask)
    done = False
    try:
        css = [weasyprint.CSS(string=text(s), url_fetcher=refuse) for s in styles]
        # base_url is a name only: relative URLs resolve against it, and then reach refuse().
        html = weasyprint.HTML(string=text(src), base_url=os.path.abspath(src), url_fetcher=refuse)
        html.write_pdf(part, stylesheets=css)
        if not asked:
            os.chmod(part, 0o666 & ~umask)
            os.replace(part, out)
            done = True
    except Exception as e:
        print(f"render-pdf.py: the render failed, no PDF is left: {type(e).__name__}: {e}", file=sys.stderr)
        return 1
    finally:
        if os.path.exists(part):
            os.remove(part)
        if not done and os.path.exists(out):
            os.remove(out)
    if asked:
        for url in dict.fromkeys(asked):
            print(f"render-pdf.py: the document asks for a resource, and none is loaded: {url[:200]}",
                  file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
