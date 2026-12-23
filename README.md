# Nokogiri in Rattle

An experimental Rattle backend for the Nokogiri Ruby API on x86-64 Linux.
This project is independent of the Nokogiri maintainers. It uses the installed
gem's Ruby code and checks behavior against its native extension.

The initial focus is HTML4 fragments, Rails HTML sanitization compatibility,
CSS and XPath queries, and integration with [RattleXML](https://github.com/relationalproof/rattle-xml).
Do not rely on this prototype to sanitize untrusted input.

Licensed under Apache-2.0. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
