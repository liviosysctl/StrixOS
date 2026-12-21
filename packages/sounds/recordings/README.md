# The recordings of the stage

Two of the sounds are not made by the program but cut from recordings: the hydraulics that let a
core down and pull it up again. All three recordings are in the public domain (CC0 1.0), so
there is nothing to credit; they are named here all the same.

| Sound | Made from |
|---|---|
| `lower.wav` | the travel of "Sci-Fi Mechanical Door" by CheatinSloth, <https://freesound.org/s/739197/>, and under it the gas cylinder of "hydraulic office chair moving effect 03" by rubberduck9999, <https://freesound.org/s/678454/>, whose end stop closes the sound |
| `raise.wav` | the other travel of the same door, after the air let off in "depressurized and pressurized air tank ST.aif" by alexmol, <https://freesound.org/s/140578/> |

`lower` is a start, 0.9 s of travel in which the pitch sags under the load, and the end stop at
0.9 s, where the core arrives (`ApSheet.qml` lets it down in 900 ms). `raise` is the pressure
let off and the travel up and away with the pitch rising. Start and stop stand 7 to 9 dB above
the travel, so the sound stays discreet.

`make.sh` is how they were cut (sox), from the three files decoded to 48 kHz mono. The program
(`src/main.rs`) only sets their level to that of the other sounds.
