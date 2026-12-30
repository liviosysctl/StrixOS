# Says what two machines would say while they are tested
say() { echo "test-$1> machine # strix-step {\"run\": \"garden/$1\", \"step\": \"$2\", \"state\": \"$3\", \"number\": $4, \"of\": 2$5}"; }
say one dig begins 1
say two dig begins 1
say one dig ok 1 ', "seconds": 1.5'
echo "test-one> machine # the spade is broken"
say one water begins 2
say one water failed 2 ', "why": "No water"'
say two dig ok 1 ', "seconds": 1.0'
echo "test-two> [2.1s] test script finished in 2.1s"
exit 1
