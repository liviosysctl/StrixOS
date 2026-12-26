# The moon on one day of its month as SVG (default.nix): awk -v day=8 -f moon.awk
function sea(x, y, rx, ry, turn, dark) {
    printf "<ellipse cx=\"%s\" cy=\"%s\" rx=\"%s\" ry=\"%s\" transform=\"rotate(%s %s %s)\" opacity=\"%s\"/>", x, y, rx, ry, turn, x, y, dark
}
function spot(x, y, r, bright) {
    printf "<circle cx=\"%s\" cy=\"%s\" r=\"%s\" opacity=\"%s\"/>", x, y, r, bright
}
BEGIN {
    R = 76
    turn = cos(2 * 3.14159265358979 * day / 30)
    grows = day < 15
    # The edge of the disc on the side of the sun, and back along the line between day and night
    lit = sprintf("M100 %g A%g %g 0 0 %d 100 %g A%g %g 0 0 %d 100 %g Z", 100 - R, R, R, grows, 100 + R, (turn < 0 ? -turn : turn) * R, R, (turn < 0) == grows, 100 - R)
    print "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 200 200\"><defs>"
    print "<radialGradient id=\"ball\" cx=\"0.5\" cy=\"0.5\" r=\"0.5\"><stop offset=\"0\" stop-color=\"#f6ecd4\"/><stop offset=\"0.8\" stop-color=\"#ecdfc3\"/><stop offset=\"1\" stop-color=\"#cfc0a2\"/></radialGradient>"
    print "<filter id=\"soft\" x=\"-0.3\" y=\"-0.3\" width=\"1.6\" height=\"1.6\"><feGaussianBlur stdDeviation=\"3.4\"/></filter>"
    print "<filter id=\"edge\" x=\"-0.3\" y=\"-0.3\" width=\"1.6\" height=\"1.6\"><feGaussianBlur stdDeviation=\"1.6\"/></filter>"
    print "<filter id=\"glow\" x=\"-0.5\" y=\"-0.5\" width=\"2\" height=\"2\"><feGaussianBlur stdDeviation=\"9\"/></filter>"
    printf "<clipPath id=\"disc\"><circle cx=\"100\" cy=\"100\" r=\"%g\"/></clipPath>\n", R
    printf "<mask id=\"sun\"><path d=\"%s\" fill=\"#fff\" filter=\"url(#edge)\"/></mask></defs>\n", lit
    # Its light around it, and the part in the shadow
    printf "<path d=\"%s\" fill=\"#f1e5ca\" opacity=\"0.30\" filter=\"url(#glow)\"/>\n", lit
    printf "<circle cx=\"100\" cy=\"100\" r=\"%g\" fill=\"#f1e5ca\" fill-opacity=\"0.055\" stroke=\"#f1e5ca\" stroke-opacity=\"0.20\"/>\n", R
    print "<g clip-path=\"url(#disc)\"><g mask=\"url(#sun)\">"
    printf "<circle cx=\"100\" cy=\"100\" r=\"%g\" fill=\"url(#ball)\"/>\n<g fill=\"#7d7362\" filter=\"url(#soft)\">", R
    sea(76, 70, 22, 18, -20, 0.52)     # Imbrium
    sea(113, 73, 11, 10, 0, 0.60)      # Serenitatis
    sea(126, 90, 14, 10, 25, 0.62)     # Tranquillitatis
    sea(153, 80, 6, 8, 0, 0.62)        # Crisium
    sea(145, 103, 7, 11, -15, 0.52)    # Fecunditatis
    sea(128, 112, 6, 6, 0, 0.48)       # Nectaris
    sea(48, 92, 17, 30, 12, 0.50)      # Procellarum
    sea(86, 125, 15, 10, 10, 0.46)     # Nubium
    sea(62, 128, 8, 8, 0, 0.52)        # Humorum
    sea(92, 44, 32, 4, 4, 0.34)        # Frigoris
    sea(100, 92, 7, 5, 0, 0.40)        # Vaporum
    print "</g><g fill=\"#fff8e6\" filter=\"url(#edge)\">"
    spot(92, 155, 4.5, 0.75)           # Tycho
    spot(74, 94, 3.6, 0.60)            # Copernicus
    spot(56, 88, 2.4, 0.55)            # Kepler
    spot(60, 74, 2.2, 0.60)            # Aristarchus
    spot(136, 134, 5, 0.22)
    spot(110, 140, 7, 0.18)
    print "</g></g></g></svg>"
}
