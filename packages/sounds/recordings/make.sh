#!/bin/sh
# make.sh: the two hydraulic sounds of Aperture's stage from three recordings in the public domain
set -eu
door=fs739197_scifi_piston_door.wav    # "Sci-Fi Mechanical Door" by CheatinSloth, freesound.org/s/739197, CC0
chair=fs678454_office_chair03.wav      # "hydraulic office chair moving effect 03" by rubberduck9999, freesound.org/s/678454, CC0
tank=fs140578_air_tank.wav             # "depressurized and pressurized air tank ST.aif" by alexmol, freesound.org/s/140578, CC0
squeeze="compand 0.004,0.09 6:-70,-62,-36,-29,-14,-15,0,-10 0 -90 0.004"

# lower: a cylinder lets something down. The start, 0.9 s of travel in which the pitch sags
# under the load, the end stop of a gas cylinder at 0.88 s, and what is left of the pressure.
sox $door a.wav trim 3.88 0.92 bend 0.12,-160,0.75 fade t 0.004 0.92 0.16
sox $chair b.wav trim 0.02 1.30 tempo 1.13 highpass 40 gain -6
sox -m -v 1 a.wav -v 1 b.wav lower-raw.wav
sox lower-raw.wav -b 16 lower.wav $squeeze fade t 0.003 0 0.06 norm -1

# raise: the pressure is let off, then the cylinder pulls up and away, the pitch rising
sox $door c.wav trim 0.38 0.92 bend 0.1,190,0.75 fade t 0.004 0.92 0.4
sox $tank d.wav trim 2.62 0.24 highpass 600 gain -14 fade t 0.004 0.24 0.08
sox -m -v 1 c.wav -v 1 d.wav raise-raw.wav
sox raise-raw.wav -b 16 raise.wav $squeeze fade t 0.003 0 0.06 norm -1
