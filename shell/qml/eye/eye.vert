// The eye of a core (ApEye): where on the eye a point lies, and from where it is seen. The
// mesh is the core's own eye, a shallow dome on the axis of the core (x to the front, y up);
// its radius is 5.36 units of the model.
VARYING vec2 spot;
VARYING vec3 sight;

void MAIN()
{
    // Across the eye as one looks at it: to the right is -z, up is y; 1 at the rim of the dome
    spot = vec2(-VERTEX.z, VERTEX.y) / 5.36;
    // From the camera to this point, in the frame of the eye, for the layers that lie deeper
    vec3 camera = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION, 1.0)).xyz;
    sight = VERTEX - camera;
    POSITION = MODELVIEWPROJECTION_MATRIX * vec4(VERTEX, 1.0);
}
