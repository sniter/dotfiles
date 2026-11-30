# Keep this entry point compatible with both BSD Make and GNU Make.
# Platform-specific makefiles still use the GNU Make helpers in config.mk.
GIT_EMAIL =

.PHONY: zsh ssh ssh/github ssh/codeberg

zsh:
	chsh -s /bin/zsh

ssh: ssh/github ssh/codeberg

ssh/github ssh/codeberg:
	@case "$@" in \
		ssh/github) host=github.com ;; \
		ssh/codeberg) host=codeberg.org ;; \
	esac; \
	email="$(GIT_EMAIL)"; \
	if [ -z "$$email" ]; then \
		email=$$(printf '%s' c25pdGVyQGdtYWlsLmNvbQo= | base64 -d); \
	fi; \
	key="$$HOME/.ssh/$$host/git/id_ed25519"; \
	mkdir -p "$${key%/*}" && \
	ssh-keygen -t ed25519 -C "$$email" -f "$$key" && \
	cat "$$key.pub"

