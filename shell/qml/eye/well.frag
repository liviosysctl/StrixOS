// The housing of a core's eye (ApCore3D): its own picture, lit as everything is, and the
// light of the eye on it. As in the game the well glows in the colour of the eye, strongest
// right around the glass and deep in, fading towards the face, and deeper in colour than the
// eye itself, as light thrown on a wall is.
VARYING vec3 place;

void MAIN()
{
    // Darker than the face, so the light of the eye on it keeps its colour
    BASE_COLOR = vec4(texture(picture, UV0).rgb * 0.55, 1.0);
    ROUGHNESS = 0.45;
    METALNESS = 0.0;
    float r = length(place.yz);
    float near = exp(-max(r - 4.6, 0.0) / 0.9) * mix(0.35, 1.0, smoothstep(13.0, 10.6, place.x));
    vec3 deep = tint.rgb * mix(vec3(1.0), tint.rgb, 0.8);
    EMISSIVE_COLOR = deep * glow * near;
}
