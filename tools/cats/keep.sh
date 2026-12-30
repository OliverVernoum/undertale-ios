#!/bin/bash
# keep.sh branch: out/ becomes that branch
gh auth setup-git; cd out && git init -q -b "$1" && git add -A && git -c user.name=build -c user.email=build@localhost commit -qm "$1" && git push -qf "https://github.com/$GITHUB_REPOSITORY" "$1"
