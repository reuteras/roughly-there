# The site at roughlythere.app, built with Pelican. Dependencies are pinned in uv.lock.

PELICAN = uv run --locked pelican

.PHONY: help publish serve clean

help:
	@echo 'make publish   build the site in output/ (what Cloudflare and CI run)'
	@echo 'make serve     build, rebuild on change, and serve on http://localhost:8000'
	@echo 'make clean     remove output/'

publish:
	$(PELICAN) --fatal warnings -s pelicanconf.py

serve:
	$(PELICAN) --autoreload --listen -s pelicanconf.py -e SITEURL='"http://localhost:8000"'

clean:
	rm -rf output
