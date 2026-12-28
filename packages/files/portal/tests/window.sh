#!/bin/sh
# Stands in for the window Files. What it does with a question is a script of the test, $RIG/act,
# which finds the question in $question, its title in $title and the place for the answer in
# $answer. What it is to show it only writes down.
if [ "$1" = --ask ]; then
    question=$2
    title=$(sed 's/.*"title":"\([^"]*\)".*/\1/' "$question")
    answer=$(sed 's/.*"answer":"\([^"]*\)".*/\1/' "$question")
    cp "$question" "$RIG/part.$$"
    mv "$RIG/part.$$" "$RIG/question-$title"
    . "$RIG/act"
else
    printf '%s\n' "token=$XDG_ACTIVATION_TOKEN" "$@" > "$RIG/part.$$"
    mv "$RIG/part.$$" "$RIG/shown-$$"
fi
