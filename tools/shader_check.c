// Compiles and links pairs of GLSL ES sources in an OpenGL ES 3.0 context, unchanged, as the engine does. Used by inspect_game.py --shaders.
//   cc -o shader_check shader_check.c -lEGL -lGLESv2 ; shader_check path/of/name...   reads name.vert, name.frag, name.attributes
// Mesa accepts more than Apple's compiler: a shader that passes here can still fail on an iPhone.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>

static char* slurp(const char* base, const char* ending) {
    char path[4096];
    snprintf(path, sizeof(path), "%s%s", base, ending);
    FILE* f = fopen(path, "rb");
    if (!f) { perror(path); exit(2); }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    rewind(f);
    char* text = calloc(1, (size_t) size + 1);
    if (!text || fread(text, 1, (size_t) size, f) != (size_t) size) exit(2);
    fclose(f);
    return text;
}

static void firstLines(const char* what, const char* log) {
    printf("  %s:", what);
    for (int lines = 0; *log && lines < 4; log++) { putchar(*log == '\n' ? ' ' : *log); lines += *log == '\n'; }
    putchar('\n');
}

static GLuint compile(GLenum type, const char* source) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, 1, &source, NULL);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (ok) return shader;
    char log[2000] = "";
    glGetShaderInfoLog(shader, sizeof(log), NULL, log);
    firstLines(type == GL_VERTEX_SHADER ? "vertex" : "fragment", log);
    return 0;
}

int main(int argc, char** argv) {
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_SURFACELESS_MESA, EGL_DEFAULT_DISPLAY, NULL);
    EGLConfig config;
    EGLint count = 0;
    EGLint wanted[] = { EGL_SURFACE_TYPE, 0, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_NONE };
    EGLint version[] = { EGL_CONTEXT_MAJOR_VERSION, 3, EGL_CONTEXT_MINOR_VERSION, 0, EGL_NONE };
    if (!eglInitialize(display, NULL, NULL) || !eglBindAPI(EGL_OPENGL_ES_API) || !eglChooseConfig(display, wanted, &config, 1, &count) || !count
        || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, eglCreateContext(display, config, EGL_NO_CONTEXT, version))) {
        fprintf(stderr, "no OpenGL ES 3 context\n");
        return 2;
    }
    int failed = 0;
    for (int i = 1; i < argc; i++) {
        const char* name = strrchr(argv[i], '/') ? strrchr(argv[i], '/') + 1 : argv[i];
        char* vertex = slurp(argv[i], ".vert"), * fragment = slurp(argv[i], ".frag"), * attributes = slurp(argv[i], ".attributes");
        printf("%s\n", name);
        GLuint a = compile(GL_VERTEX_SHADER, vertex), b = compile(GL_FRAGMENT_SHADER, fragment);
        GLint ok = 0;
        if (a && b) {
            GLuint program = glCreateProgram();
            glAttachShader(program, a);
            glAttachShader(program, b);
            GLuint index = 0;
            for (char* line = strtok(attributes, "\n"); line; line = strtok(NULL, "\n")) glBindAttribLocation(program, index++, line);
            glLinkProgram(program);
            glGetProgramiv(program, GL_LINK_STATUS, &ok);
            char log[2000] = "";
            if (!ok) { glGetProgramInfoLog(program, sizeof(log), NULL, log); firstLines("link", log); }
            glDeleteProgram(program);
        }
        puts(ok ? "  ok" : "  FAILED");
        failed += !ok;
        free(vertex); free(fragment); free(attributes);
    }
    printf("%d of %d compile\n", argc - 1 - failed, argc - 1);
    return failed != 0;
}
