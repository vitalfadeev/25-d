#!/bin/bash
_NAME=25-d
git init
git add -A .
git commit -m "init"
git remote add origin git@github.com:vitalfadeev/${_NAME}.git
git push --set-upstream origin master
