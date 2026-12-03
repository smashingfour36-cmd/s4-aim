#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
#import <pthread.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <math.h>

// ================= GLES CONSTANTS & RUNTIME TYPES (NO -framework OpenGLES NEEDED) =================
typedef unsigned int   GLenum;
typedef unsigned char  GLboolean;
typedef int            GLint;
typedef int            GLsizei;
typedef unsigned int   GLuint;
typedef float          GLfloat;
typedef float          GLclampf;
typedef char           GLchar;
typedef unsigned int   GLbitfield;

#define MC_GL_COLOR_BUFFER_BIT      0x4000
#define MC_GL_ACTIVE_UNIFORMS       0x8B86
#define MC_GL_TRIANGLES             0x0004
#define MC_GL_LINES                 0x0001
#define MC_GL_TEXTURE_2D            0x0DE1

typedef void      (*fn_glDrawElements)(GLenum mode, GLsizei count, GLenum type, const void *indices);
typedef void      (*fn_glUseProgram)(GLuint program);
typedef void      (*fn_glUniformMatrix4fv)(GLint location, GLsizei count, GLboolean transpose, const GLfloat *value);
typedef void      (*fn_glUniform4fv)(GLint location, GLsizei count, const GLfloat *value);
typedef void      (*fn_glUniform4f)(GLint location, GLfloat x, GLfloat y, GLfloat z, GLfloat w);
typedef void      (*fn_glViewport)(GLint x, GLint y, GLsizei width, GLsizei height);
typedef void      (*fn_glClear)(GLbitfield mask);
typedef void      (*fn_glBindTexture)(GLenum target, GLuint texture);
typedef void      (*fn_glDepthRangef)(GLclampf zNear, GLclampf zFar);
typedef void      (*fn_glGetProgramiv)(GLuint program, GLenum pname, GLint *params);
typedef void      (*fn_glGetActiveUniform)(GLuint program, GLuint index, GLsizei bufSize, GLsizei *length, GLint *size, GLenum *type, GLchar *name);
typedef GLint     (*fn_glGetUniformLocation)(GLuint program, const GLchar *name);

static struct {
    fn_glDrawElements       drawElements;
    fn_glUseProgram         useProgram;
    fn_glUniformMatrix4fv   uniformMatrix4fv;
    fn_glUniform4fv         uniform4fv;
    fn_glUniform4f          uniform4f;
    fn_glViewport           viewport;
    fn_glClear              clear;
    fn_glBindTexture        bindTexture;
    fn_glDepthRangef        depthRangef;
    fn_glGetProgramiv       getProgramiv;
    fn_glGetActiveUniform   getActiveUniform;
    fn_glGetUniformLocation getUniformLocation;
    int hookedCount;
    BOOL glLoaded;
} gGL = {0};

// ================= CHEAT CONFIG v3 (MAGNETIC AIMBOT + REAL-THUMB ASSIST + CHAMS + CROSSHAIR) =================
#define MC_TOGGLE_COUNT 11

typedef struct {
    BOOL wallhack;      // 0: ВХ сквозь стены (X-Ray)
    BOOL antiInvis;     // 1: Видеть невидимок (Ghost)
    BOOL espBox;        // 2: ESP рамки + точка головы
    BOOL espLines;      // 3: ESP линии к целям
    BOOL aimbot;        // 4: Aimbot (Магнитная наводка)
    BOOL aimHoldMode;   // 5: Только по кн. AIM (ВЫКЛ = всегда авто в FOV)
    BOOL invertY;       // 6: Инверсия Y (если тянет вверх/вниз наоборот)
    BOOL invertX;       // 7: Инверсия X (если тянет влево/вправо наоборот)
    BOOL crosshair;     // 8: Снайперский прицел (No-Scope центр)
    BOOL chamsColor;    // 9: Цветная подсветка (Chams)
    BOOL wideFov;       // 10: Широкий обзор (Wide FOV)
    float aimFovPx;     // Радиус круга FOV в pt (50..240)
    float aimGain;      // Скорость наводки (0.06..0.50, по умолч. 0.22)
    float headWorldH;   // Высота точки прицела (0.2..3.5)
    float minSelfDist;  // Отсечка ближнего своего героя (1.0..20.0)
} MCConfig;

static MCConfig gCfg = {
    YES,  // wallhack
    YES,  // antiInvis
    YES,  // espBox
    YES,  // espLines
    YES,  // aimbot
    NO,   // aimHoldMode (ПО УМОЛЧАНИЮ ВЫКЛ -> аим работает СРАЗУ в круге FOV!)
    NO,   // invertY
    NO,   // invertX
    YES,  // crosshair
    NO,   // chamsColor
    NO,   // wideFov
    130.0f, // aimFovPx
    0.22f,  // aimGain
    1.30f,  // headWorldH
    5.5f    // minSelfDist
};

static BOOL *mcCfgFlagPtr(MCConfig *c, int idx) {
    switch (idx) {
        case 0:  return &c->wallhack;
        case 1:  return &c->antiInvis;
        case 2:  return &c->espBox;
        case 3:  return &c->espLines;
        case 4:  return &c->aimbot;
        case 5:  return &c->aimHoldMode;
        case 6:  return &c->invertY;
        case 7:  return &c->invertX;
        case 8:  return &c->crosshair;
        case 9:  return &c->chamsColor;
        case 10: return &c->wideFov;
        default: return NULL;
    }
}

// ================= PER-PROGRAM MATRIX CACHE & TARGET EXTRACTION =================
#define MAX_PROGS 160
#define MAX_TARGETS 40

typedef struct {
    GLuint prog;
    BOOL inspected;
    BOOL is3D;
    BOOL isSkinned;
    GLint locMVP;
    GLint locMV;
    GLint locP;
    GLint locColor;
    GLint locPalette;
    int uniformCount;
    float mvp[16];
    float mv[16];
    float p[16];
    uint32_t mvpFrame;
    uint32_t mvFrame;
    uint32_t pFrame;
} MCProgInfo;

typedef struct {
    float aimX, aimY;
    float feetX, feetY;
    float dist;
    float boxH;
    GLuint texId;
    GLsizei vertCount;
    BOOL isInvisible;
    BOOL isSelfCandidate;
} MCTarget;

static MCProgInfo gProgs[MAX_PROGS];
static int gProgCount = 0;

static uint32_t gGLFrameId = 1;
static GLuint gCurProg = 0;
static GLuint gCurTex = 0;
static GLint  gVP[4] = {0, 0, 1, 1};
static float  gGlobalPerspP[16];
static uint32_t gGlobalPerspFrame = 0;
static BOOL   gPaletteSetThisDraw = NO;
static float  gCurColor[4] = {1.0f, 1.0f, 1.0f, 1.0f};
static BOOL   gColorSetThisDraw = NO;

static pthread_mutex_t gTargetLock = PTHREAD_MUTEX_INITIALIZER;
static MCTarget gBuildTargets[MAX_TARGETS];
static int      gBuildCount = 0;
static MCTarget gFrameTargets[MAX_TARGETS];
static int      gFrameCount = 0;
static uint32_t gTotalDraws = 0;
static uint32_t gSkinnedDraws = 0;

static volatile int gLogCaptureState = 0;
static FILE *gLogFP = NULL;
static int gLogDrawsLogged = 0;
static char gLogPath[512] = {0};

static inline void mulMat4(const float *a, const float *b, float *out) {
    for (int col = 0; col < 4; col++) {
        for (int row = 0; row < 4; row++) {
            out[col * 4 + row] =
                a[0 * 4 + row] * b[col * 4 + 0] +
                a[1 * 4 + row] * b[col * 4 + 1] +
                a[2 * 4 + row] * b[col * 4 + 2] +
                a[3 * 4 + row] * b[col * 4 + 3];
        }
    }
}

static inline BOOL isPerspectiveMatrix(const float *m) {
    return (fabsf(m[11] + 1.0f) < 0.08f && fabsf(m[15]) < 0.02f && fabsf(m[0]) > 0.15f && fabsf(m[5]) > 0.15f);
}

static inline BOOL is3DPerspMVP(const float *mvp) {
    float wVecLen = sqrtf(mvp[3]*mvp[3] + mvp[7]*mvp[7] + mvp[11]*mvp[11]);
    return (wVecLen > 0.001f);
}

static inline BOOL projectPointMVP(const float *mvp, float x, float y, float z, float *outNx, float *outNy, float *outW) {
    float cx = mvp[0]*x + mvp[4]*y + mvp[8]*z  + mvp[12];
    float cy = mvp[1]*x + mvp[5]*y + mvp[9]*z  + mvp[13];
    float cw = mvp[3]*x + mvp[7]*y + mvp[11]*z + mvp[15];
    if (cw <= 0.20f) return NO;
    float ndcX = cx / cw;
    float ndcY = cy / cw;
    if (ndcX < -1.25f || ndcX > 1.25f || ndcY < -1.25f || ndcY > 1.25f) return NO;
    *outNx = (ndcX + 1.0f) * 0.5f;
    *outNy = (1.0f - ndcY) * 0.5f;
    *outW  = cw;
    return YES;
}

static MCProgInfo *getProgInfo(GLuint prog) {
    if (prog == 0) return NULL;
    for (int i = 0; i < gProgCount; i++) {
        if (gProgs[i].prog == prog) return &gProgs[i];
    }
    if (gProgCount >= MAX_PROGS) return NULL;
    MCProgInfo *pi = &gProgs[gProgCount++];
    memset(pi, 0, sizeof(*pi));
    pi->prog = prog;
    pi->locMVP = pi->locMV = pi->locP = pi->locColor = pi->locPalette = -1;

    if (gGL.getProgramiv && gGL.getActiveUniform && gGL.getUniformLocation) {
        GLint nU = 0;
        gGL.getProgramiv(prog, MC_GL_ACTIVE_UNIFORMS, &nU);
        pi->uniformCount = (int)nU;
        for (GLint i = 0; i < nU && i < 64; i++) {
            GLchar nm[128] = {0};
            GLsizei len = 0; GLint sz = 0; GLenum tp = 0;
            gGL.getActiveUniform(prog, (GLuint)i, (GLsizei)sizeof(nm) - 1, &len, &sz, &tp, nm);
            if (len <= 0) continue;
            GLint loc = gGL.getUniformLocation(prog, nm);

            if (strcasestr(nm, "Palette") || strcasestr(nm, "Bone") || strcasestr(nm, "Skin") || (sz >= 12 && strcasestr(nm, "Mat"))) {
                pi->isSkinned = YES;
                if (pi->locPalette < 0) pi->locPalette = loc;
            }
            if (strcasestr(nm, "MVP")) {
                pi->locMVP = loc; pi->is3D = YES;
            } else if (strcmp(nm, "CC_MVMatrix") == 0 || strcasestr(nm, "ModelView")) {
                pi->locMV = loc; pi->is3D = YES;
            } else if (strcmp(nm, "CC_PMatrix") == 0 || strcasestr(nm, "Proj")) {
                pi->locP = loc; pi->is3D = YES;
            } else if (strcasestr(nm, "u_color") || strcasestr(nm, "Color")) {
                if (pi->locColor < 0) pi->locColor = loc;
            }
        }
    }
    pi->inspected = YES;
    return pi;
}

static BOOL buildCurrentDrawMVP(const MCProgInfo *pi, float *outMVP, float *outLocalScaleY) {
    *outLocalScaleY = 1.0f;
    if (!pi) return NO;

    BOOL haveMV = (pi->locMV >= 0 && pi->mvFrame == gGLFrameId);
    if (haveMV) {
        float sy = sqrtf(pi->mv[4]*pi->mv[4] + pi->mv[5]*pi->mv[5] + pi->mv[6]*pi->mv[6]);
        if (sy > 1e-4f && sy < 1e4f) *outLocalScaleY = sy;
    }

    if (pi->locMVP >= 0 && pi->mvpFrame == gGLFrameId && is3DPerspMVP(pi->mvp)) {
        memcpy(outMVP, pi->mvp, 16 * sizeof(float));
        return YES;
    }
    if (haveMV) {
        if (pi->locP >= 0 && pi->pFrame == gGLFrameId && isPerspectiveMatrix(pi->p)) {
            mulMat4(pi->p, pi->mv, outMVP);
            return is3DPerspMVP(outMVP);
        }
        if (gGlobalPerspFrame == gGLFrameId) {
            mulMat4(gGlobalPerspP, pi->mv, outMVP);
            return is3DPerspMVP(outMVP);
        }
    }
    return NO;
}

static void recordTargetCandidate(const float *mvp, float localScaleY, GLsizei count) {
    float localHeadY = gCfg.headWorldH / (localScaleY > 1e-4f ? localScaleY : 1.0f);

    float fx = 0, fy = 0, fw = 0;
    float hx = 0, hy = 0, hw = 0;
    if (!projectPointMVP(mvp, 0.0f, 0.0f, 0.0f, &fx, &fy, &fw)) return;
    if (!projectPointMVP(mvp, 0.0f, localHeadY, 0.0f, &hx, &hy, &hw)) {
        hx = fx; hy = fy - 0.08f; hw = fw;
    }

    float zx = 0, zy = 0, zw = 0;
    if (projectPointMVP(mvp, 0.0f, 0.0f, localHeadY, &zx, &zy, &zw)) {
        if (zy < hy - 0.015f && zy < fy - 0.015f) {
            hx = zx; hy = zy; hw = zw;
        }
    }

    if (hy > fy) { float tmp = hy; hy = fy; fy = tmp; }

    float dist = (hw > 0.2f) ? hw : fw;
    if (dist < 0.5f || dist > 600.0f) return;

    float bh = fy - hy;
    if (bh < 0.015f) bh = 0.04f;
    if (bh > 0.70f) bh = 0.70f;

    for (int i = 0; i < gBuildCount; i++) {
        float dx = fabsf(gBuildTargets[i].aimX - hx);
        float dy = fabsf(gBuildTargets[i].aimY - hy);
        float dw = fabsf(gBuildTargets[i].dist - dist);
        float distTol = fmaxf(2.5f, dist * 0.14f);
        if (dx < 0.055f && dy < 0.10f && dw < distTol) {
            if (hy < gBuildTargets[i].aimY) gBuildTargets[i].aimY = hy;
            if (fy > gBuildTargets[i].feetY) gBuildTargets[i].feetY = fy;
            gBuildTargets[i].boxH = fmaxf(gBuildTargets[i].feetY - gBuildTargets[i].aimY, gBuildTargets[i].boxH);
            if (count > gBuildTargets[i].vertCount) gBuildTargets[i].vertCount = count;
            if (gColorSetThisDraw && gCurColor[3] < 0.85f) gBuildTargets[i].isInvisible = YES;
            return;
        }
    }

    if (gBuildCount < MAX_TARGETS) {
        MCTarget *t = &gBuildTargets[gBuildCount++];
        t->aimX = hx; t->aimY = hy;
        t->feetX = fx; t->feetY = fy;
        t->dist = dist;
        t->boxH = bh;
        t->texId = gCurTex;
        t->vertCount = count;
        t->isInvisible = (gColorSetThisDraw && gCurColor[3] < 0.85f);
        t->isSelfCandidate = NO;
    }
}

// Безопасная отсечка ТОЛЬКО своего персонажа (никогда не удаляет врага в прицеле!)
static void filterSelfTargets(MCTarget *arr, int cnt) {
    for (int i = 0; i < cnt; i++) {
        arr[i].isSelfCandidate = (arr[i].dist < gCfg.minSelfDist);
    }
}

// ================= HOOKED OPENGL ES FUNCTIONS =================
static void hk_glClear(GLbitfield mask) {
    if (mask & MC_GL_COLOR_BUFFER_BIT) {
        filterSelfTargets(gBuildTargets, gBuildCount);

        pthread_mutex_lock(&gTargetLock);
        gFrameCount = gBuildCount;
        if (gFrameCount > 0) memcpy(gFrameTargets, gBuildTargets, (size_t)gFrameCount * sizeof(MCTarget));
        gBuildCount = 0;
        pthread_mutex_unlock(&gTargetLock);

        gGLFrameId++;
        if (gGLFrameId == 0) gGLFrameId = 1;

        if (gLogCaptureState == 1) {
            gLogFP = fopen(gLogPath, "w");
            if (gLogFP) {
                gLogCaptureState = 2;
                gLogDrawsLogged = 0;
                fprintf(gLogFP, "=== MILKCHOCO LIVE OPENGL ES FRAME LOG v3 ===\n");
                fprintf(gLogFP, "Hooked=%d  Viewport=%d,%d %dx%d  Progs=%d\n",
                        gGL.hookedCount, gVP[0], gVP[1], gVP[2], gVP[3], gProgCount);
                for (int i = 0; i < gProgCount; i++) {
                    MCProgInfo *pi = &gProgs[i];
                    fprintf(gLogFP, "  prog=%u uni=%d 3D=%d skin=%d mvp=%d mv=%d p=%d col=%d pal=%d\n",
                            pi->prog, pi->uniformCount, pi->is3D, pi->isSkinned,
                            pi->locMVP, pi->locMV, pi->locP, pi->locColor, pi->locPalette);
                }
                fprintf(gLogFP, "\n--- Draw Calls ---\n");
            } else {
                gLogCaptureState = 3;
            }
        } else if (gLogCaptureState == 2) {
            if (gLogFP) {
                fprintf(gLogFP, "=== END FRAME (draws=%u skinned=%u targets=%d) ===\n",
                        gTotalDraws, gSkinnedDraws, gFrameCount);
                for (int i = 0; i < gFrameCount; i++) {
                    fprintf(gLogFP, "  TGT[%d]: aim=(%.2f,%.2f) feet=(%.2f,%.2f) dist=%.2f boxH=%.2f self=%d invis=%d tex=%u\n",
                            i, gFrameTargets[i].aimX, gFrameTargets[i].aimY,
                            gFrameTargets[i].feetX, gFrameTargets[i].feetY,
                            gFrameTargets[i].dist, gFrameTargets[i].boxH,
                            gFrameTargets[i].isSelfCandidate, gFrameTargets[i].isInvisible, gFrameTargets[i].texId);
                }
                fclose(gLogFP);
                gLogFP = NULL;
            }
            gLogCaptureState = 3;
        }
    }
    if (gGL.clear) gGL.clear(mask);
}

static void hk_glViewport(GLint x, GLint y, GLsizei width, GLsizei height) {
    gVP[0] = x; gVP[1] = y; gVP[2] = width; gVP[3] = height;
    if (gGL.viewport) gGL.viewport(x, y, width, height);
}

static void hk_glBindTexture(GLenum target, GLuint texture) {
    if (target == MC_GL_TEXTURE_2D) gCurTex = texture;
    if (gGL.bindTexture) gGL.bindTexture(target, texture);
}

static void hk_glUseProgram(GLuint program) {
    gCurProg = program;
    gPaletteSetThisDraw = NO;
    gColorSetThisDraw = NO;
    if (program != 0) getProgInfo(program);
    if (gGL.useProgram) gGL.useProgram(program);
}

static void hk_glUniformMatrix4fv(GLint location, GLsizei count, GLboolean transpose, const GLfloat *value) {
    if (value && count >= 1) {
        MCProgInfo *pi = getProgInfo(gCurProg);
        if (pi) {
            if (location == pi->locMVP) {
                memcpy(pi->mvp, value, 16 * sizeof(float));
                pi->mvpFrame = gGLFrameId;
            } else if (location == pi->locMV) {
                memcpy(pi->mv, value, 16 * sizeof(float));
                pi->mvFrame = gGLFrameId;
            } else if (location == pi->locP) {
                BOOL isP = isPerspectiveMatrix(value);
                if (gCfg.wideFov && isP) {
                    float modP[16];
                    memcpy(modP, value, 16 * sizeof(float));
                    modP[0] *= 0.80f;
                    modP[5] *= 0.80f;
                    memcpy(pi->p, modP, 16 * sizeof(float));
                    pi->pFrame = gGLFrameId;
                    memcpy(gGlobalPerspP, modP, 16 * sizeof(float));
                    gGlobalPerspFrame = gGLFrameId;
                    if (gGL.uniformMatrix4fv) gGL.uniformMatrix4fv(location, count, transpose, modP);
                    return;
                }
                memcpy(pi->p, value, 16 * sizeof(float));
                pi->pFrame = gGLFrameId;
                if (isP) {
                    memcpy(gGlobalPerspP, value, 16 * sizeof(float));
                    gGlobalPerspFrame = gGLFrameId;
                }
            } else if (count >= 3 && location == pi->locPalette) {
                gPaletteSetThisDraw = YES;
            }
        }
        if (count >= 4) gPaletteSetThisDraw = YES;
    }
    if (gGL.uniformMatrix4fv) gGL.uniformMatrix4fv(location, count, transpose, value);
}

static void hk_glUniform4fv(GLint location, GLsizei count, const GLfloat *value) {
    if (value) {
        MCProgInfo *pi = getProgInfo(gCurProg);
        if (count >= 9) {
            gPaletteSetThisDraw = YES;
            if (pi) pi->isSkinned = YES;
        } else if (count == 1 && pi && location == pi->locColor) {
            memcpy(gCurColor, value, 4 * sizeof(float));
            gColorSetThisDraw = YES;
        }
    }
    if (gGL.uniform4fv) gGL.uniform4fv(location, count, value);
}

static void hk_glUniform4f(GLint location, GLfloat x, GLfloat y, GLfloat z, GLfloat w) {
    MCProgInfo *pi = getProgInfo(gCurProg);
    if (pi && location == pi->locColor) {
        gCurColor[0] = x; gCurColor[1] = y; gCurColor[2] = z; gCurColor[3] = w;
        gColorSetThisDraw = YES;
    }
    if (gGL.uniform4f) gGL.uniform4f(location, x, y, z, w);
}

static void hk_glDrawElements(GLenum mode, GLsizei count, GLenum type, const void *indices) {
    gTotalDraws++;
    MCProgInfo *pi = getProgInfo(gCurProg);
    BOOL isSkinned = (gPaletteSetThisDraw || (pi && pi->isSkinned));

    float effMVP[16], localScaleY = 1.0f;
    BOOL haveMVP = buildCurrentDrawMVP(pi, effMVP, &localScaleY);

    if (gLogCaptureState == 2 && gLogFP && gLogDrawsLogged < 200 && mode == MC_GL_TRIANGLES && count >= 40) {
        gLogDrawsLogged++;
        float nx = 0, ny = 0, nw = 0;
        BOOL projOk = haveMVP ? projectPointMVP(effMVP, 0, 0, 0, &nx, &ny, &nw) : NO;
        fprintf(gLogFP, "  DRAW prog=%u cnt=%d tex=%u skin=%d sy=%.3f proj=%d (%.2f,%.2f w=%.2f)\n",
                gCurProg, count, gCurTex, isSkinned, localScaleY, projOk, nx, ny, nw);
    }

    BOOL isPlayerMesh = (isSkinned && mode == MC_GL_TRIANGLES && count >= 60);
    if (isPlayerMesh) {
        gSkinnedDraws++;
        float fx = 0, fy = 0, fw = 0;
        BOOL onScreen = haveMVP ? projectPointMVP(effMVP, 0.0f, 0.0f, 0.0f, &fx, &fy, &fw) : NO;
        if (haveMVP) recordTargetCandidate(effMVP, localScaleY, count);

        BOOL isRemote = (!onScreen) || (fw >= gCfg.minSelfDist);
        BOOL appliedWH = NO;
        BOOL appliedColor = NO;

        if (gCfg.wallhack && isRemote && gGL.depthRangef) {
            gGL.depthRangef(0.0f, 0.02f);
            appliedWH = YES;
        }
        if (isRemote && pi && pi->locColor >= 0 && gGL.uniform4fv) {
            if (gCfg.antiInvis && gColorSetThisDraw && gCurColor[3] < 0.85f) {
                const float bright[4] = { 1.0f, 0.18f, 0.95f, 1.0f };
                gGL.uniform4fv(pi->locColor, 1, bright);
                appliedColor = YES;
            } else if (gCfg.chamsColor) {
                const float neon[4] = { 1.0f, 0.25f, 0.22f, 1.0f };
                gGL.uniform4fv(pi->locColor, 1, neon);
                appliedColor = YES;
            }
        }

        if (gGL.drawElements) gGL.drawElements(mode, count, type, indices);

        if (appliedColor && pi && pi->locColor >= 0 && gGL.uniform4fv) {
            gGL.uniform4fv(pi->locColor, 1, gCurColor);
        }
        if (appliedWH && gGL.depthRangef) {
            gGL.depthRangef(0.0f, 1.0f);
        }
        gPaletteSetThisDraw = NO;
        return;
    }

    if (gGL.drawElements) gGL.drawElements(mode, count, type, indices);
    gPaletteSetThisDraw = NO;
}

// ================= SAFE MACH-O SYMBOL REBINDING =================
typedef struct {
    const char *name;
    void *replacement;
    void **replaced;
} MCRebind;

static void rebindSection64(const struct section_64 *sect, intptr_t slide,
                            const struct nlist_64 *symtab, const char *strtab,
                            const uint32_t *indirect_symtab,
                            MCRebind *rebinds, size_t rebindCount, BOOL needProtect) {
    uint32_t *indirect_indices = (uint32_t *)(indirect_symtab + sect->reserved1);
    void **bindings = (void **)((uintptr_t)slide + (uintptr_t)sect->addr);
    size_t count = (size_t)(sect->size / sizeof(void *));

    for (size_t i = 0; i < count; i++) {
        uint32_t symtab_index = indirect_indices[i];
        if (symtab_index == INDIRECT_SYMBOL_ABS || symtab_index == INDIRECT_SYMBOL_LOCAL ||
            symtab_index == (INDIRECT_SYMBOL_LOCAL | INDIRECT_SYMBOL_ABS)) continue;

        uint32_t strtab_offset = symtab[symtab_index].n_un.n_strx;
        const char *sym_name = strtab + strtab_offset;
        if (!sym_name || sym_name[0] != '_') continue;
        const char *clean = sym_name + 1;

        for (size_t r = 0; r < rebindCount; r++) {
            if (strcmp(clean, rebinds[r].name) == 0) {
                if (rebinds[r].replaced && *(rebinds[r].replaced) == NULL) {
                    void *realFn = dlsym(RTLD_DEFAULT, clean);
                    if (realFn) *(rebinds[r].replaced) = realFn;
                    else *(rebinds[r].replaced) = bindings[i];
                }
                if (needProtect) {
                    uintptr_t page = (uintptr_t)&bindings[i] & ~(uintptr_t)(vm_page_size - 1);
                    vm_protect(mach_task_self(), (vm_address_t)page, vm_page_size, FALSE,
                               VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
                }
                bindings[i] = rebinds[r].replacement;
                gGL.hookedCount++;
                break;
            }
        }
    }
}

static void installGLESHooks(void) {
    if (gGL.glLoaded) return;
    void *glH = dlopen("/System/Library/Frameworks/OpenGLES.framework/OpenGLES", RTLD_LAZY | RTLD_NOLOAD);
    if (!glH) glH = RTLD_DEFAULT;

    gGL.drawElements       = dlsym(glH, "glDrawElements");
    gGL.useProgram         = dlsym(glH, "glUseProgram");
    gGL.uniformMatrix4fv   = dlsym(glH, "glUniformMatrix4fv");
    gGL.uniform4fv         = dlsym(glH, "glUniform4fv");
    gGL.uniform4f          = dlsym(glH, "glUniform4f");
    gGL.viewport           = dlsym(glH, "glViewport");
    gGL.clear              = dlsym(glH, "glClear");
    gGL.bindTexture        = dlsym(glH, "glBindTexture");
    gGL.depthRangef        = dlsym(glH, "glDepthRangef");
    gGL.getProgramiv       = dlsym(glH, "glGetProgramiv");
    gGL.getActiveUniform   = dlsym(glH, "glGetActiveUniform");
    gGL.getUniformLocation = dlsym(glH, "glGetUniformLocation");

    const struct mach_header_64 *hdr = (const struct mach_header_64 *)_dyld_get_image_header(0);
    intptr_t slide = _dyld_get_image_vmaddr_slide(0);
    if (!hdr || hdr->magic != MH_MAGIC_64) return;

    const struct segment_command_64 *linkedit_seg = NULL;
    const struct symtab_command *symtab_cmd = NULL;
    const struct dysymtab_command *dysymtab_cmd = NULL;

    const uint8_t *cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) linkedit_seg = seg;
        } else if (lc->cmd == LC_SYMTAB) {
            symtab_cmd = (const struct symtab_command *)lc;
        } else if (lc->cmd == LC_DYSYMTAB) {
            dysymtab_cmd = (const struct dysymtab_command *)lc;
        }
        cmdPtr += lc->cmdsize;
    }
    if (!linkedit_seg || !symtab_cmd || !dysymtab_cmd) return;

    uintptr_t linkedit_base = (uintptr_t)slide + (uintptr_t)linkedit_seg->vmaddr - (uintptr_t)linkedit_seg->fileoff;
    const struct nlist_64 *symtab = (const struct nlist_64 *)(linkedit_base + symtab_cmd->symoff);
    const char *strtab = (const char *)(linkedit_base + symtab_cmd->stroff);
    const uint32_t *indirect_symtab = (const uint32_t *)(linkedit_base + dysymtab_cmd->indirectsymoff);

    MCRebind rebinds[] = {
        { "glDrawElements",     (void *)hk_glDrawElements,     (void **)&gGL.drawElements },
        { "glUseProgram",       (void *)hk_glUseProgram,       (void **)&gGL.useProgram },
        { "glUniformMatrix4fv", (void *)hk_glUniformMatrix4fv, (void **)&gGL.uniformMatrix4fv },
        { "glUniform4fv",       (void *)hk_glUniform4fv,       (void **)&gGL.uniform4fv },
        { "glUniform4f",        (void *)hk_glUniform4f,        (void **)&gGL.uniform4f },
        { "glViewport",         (void *)hk_glViewport,         (void **)&gGL.viewport },
        { "glClear",            (void *)hk_glClear,            (void **)&gGL.clear },
        { "glBindTexture",      (void *)hk_glBindTexture,      (void **)&gGL.bindTexture },
    };
    size_t nRebinds = sizeof(rebinds) / sizeof(rebinds[0]);

    cmdPtr = (const uint8_t *)(hdr + 1);
    for (uint32_t i = 0; i < hdr->ncmds; i++) {
        const struct load_command *lc = (const struct load_command *)cmdPtr;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const struct segment_command_64 *)lc;
            BOOL isData = (strcmp(seg->segname, SEG_DATA) == 0);
            BOOL isDataConst = (strcmp(seg->segname, "__DATA_CONST") == 0);
            if (isData || isDataConst) {
                const struct section_64 *secs = (const struct section_64 *)(seg + 1);
                for (uint32_t s = 0; s < seg->nsects; s++) {
                    uint32_t st = secs[s].flags & SECTION_TYPE;
                    if (st == S_LAZY_SYMBOL_POINTERS || st == S_NON_LAZY_SYMBOL_POINTERS) {
                        rebindSection64(&secs[s], slide, symtab, strtab, indirect_symtab, rebinds, nRebinds, isDataConst);
                    }
                }
            }
        }
        cmdPtr += lc->cmdsize;
    }
    gGL.glLoaded = YES;
}

// ================= DUAL-MODE CAMERA AIM ENGINE (REAL RIGHT THUMB MAGNET + VIRTUAL TOUCH) =================
static __weak UITouch *gRealCamTouch = nil;
static __weak UIView  *gBiasTargetView = nil;
static CGPoint gRealTouchBias = {0, 0};
static CGPoint gRealTouchPrevBias = {0, 0};
static IMP gOrigSendEvent = NULL;
static IMP gOrigTouchLocation = NULL;
static IMP gOrigTouchPrevLocation = NULL;

static CGPoint mc_swizzled_locationInView(id self, SEL _cmd, UIView *view) {
    CGPoint p = ((CGPoint (*)(id, SEL, UIView *))gOrigTouchLocation)(self, _cmd, view);
    if (view && view == gBiasTargetView && self == gRealCamTouch) {
        p.x += gRealTouchBias.x;
        p.y += gRealTouchBias.y;
    }
    return p;
}

static CGPoint mc_swizzled_prevLocationInView(id self, SEL _cmd, UIView *view) {
    CGPoint p = ((CGPoint (*)(id, SEL, UIView *))gOrigTouchPrevLocation)(self, _cmd, view);
    if (view && view == gBiasTargetView && self == gRealCamTouch) {
        p.x += gRealTouchPrevBias.x;
        p.y += gRealTouchPrevBias.y;
    }
    return p;
}

@interface MCFakeTouch : UITouch
@property (nonatomic, assign) CGPoint mcLoc, mcPrev;
@property (nonatomic, assign) UITouchPhase mcPhase;
@property (nonatomic, assign) NSTimeInterval mcTime;
@property (nonatomic, weak) UIWindow *mcWin;
@property (nonatomic, weak) UIView *mcView;
@end
@implementation MCFakeTouch
- (CGPoint)locationInView:(UIView *)v { return (!v || !self.mcWin) ? self.mcLoc : [v convertPoint:self.mcLoc fromView:self.mcWin]; }
- (CGPoint)previousLocationInView:(UIView *)v { return (!v || !self.mcWin) ? self.mcPrev : [v convertPoint:self.mcPrev fromView:self.mcWin]; }
- (UITouchPhase)phase { return self.mcPhase; }
- (NSTimeInterval)timestamp { return self.mcTime; }
- (NSUInteger)tapCount { return 1; }
- (UIWindow *)window { return self.mcWin; }
- (UIView *)view { return self.mcView; }
- (UITouchType)type { return UITouchTypeDirect; }
- (CGFloat)majorRadius { return 16.0; }
- (CGFloat)majorRadiusTolerance { return 5.0; }
- (CGFloat)force { return 0.0; }
- (CGFloat)maximumPossibleForce { return 0.0; }
@end

@interface MCFakeEvent : UIEvent
@property (nonatomic, strong) NSSet<UITouch *> *mcTouches;
@property (nonatomic, assign) NSTimeInterval mcTime;
@end
@implementation MCFakeEvent
- (UIEventType)type { return UIEventTypeTouches; }
- (UIEventSubtype)subtype { return UIEventSubtypeNone; }
- (NSTimeInterval)timestamp { return self.mcTime; }
- (NSSet<UITouch *> *)allTouches { return self.mcTouches; }
- (NSSet<UITouch *> *)touchesForWindow:(UIWindow *)w { return self.mcTouches; }
- (NSSet<UITouch *> *)touchesForView:(UIView *)v { return self.mcTouches; }
- (NSArray<UITouch *> *)coalescedTouchesForTouch:(UITouch *)t { return t ? @[t] : @[]; }
- (NSArray<UITouch *> *)predictedTouchesForTouch:(UITouch *)t { return @[]; }
@end

@interface MCPassView : UIView
@end
@implementation MCPassView
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    UIView *h = [super hitTest:p withEvent:e];
    return (h == self) ? nil : h;
}
@end

// ================= FLOATING CHEAT MENU v3 + 60 FPS ESP, CROSSHAIR & MAGNETIC AIMBOT =================
@interface MCCheatUI : NSObject
@property (nonatomic, strong) MCPassView *overlay;
@property (nonatomic, strong) CAShapeLayer *espBoxLayer, *espLineLayer, *espHeadLayer, *fovLayer, *lockLayer, *crosshairLayer;
@property (nonatomic, strong) UIButton *menuBtn, *aimHoldBtn;
@property (nonatomic, strong) UILabel *hudLbl;
@property (nonatomic, strong) UIView *menuPanel;
@property (nonatomic, strong) NSMutableArray<UIButton *> *toggleBtns;
@property (nonatomic, strong) UILabel *fovValLbl, *gainValLbl, *headValLbl, *distValLbl;
@property (nonatomic, strong) CADisplayLink *displayLink;
@property (nonatomic, weak) UIWindow *gameWin;
@property (nonatomic, weak) UIView *gameView;
@property (nonatomic, assign) BOOL aimHeld;
@property (nonatomic, strong) MCFakeTouch *aimTouch;
@property (nonatomic, assign) BOOL aimTouchActive;
@property (nonatomic, assign) BOOL hasLockedTarget;
@property (nonatomic, assign) CGPoint smoothedTarget;
@property (nonatomic, assign) int frameCounter;
@end

@implementation MCCheatUI
+ (instancetype)shared {
    static MCCheatUI *s = nil;
    static dispatch_once_t o;
    dispatch_once(&o, ^{ s = [MCCheatUI new]; });
    return s;
}

- (instancetype)init {
    if (self = [super init]) {
        _toggleBtns = [NSMutableArray array];
        [self loadCfg];
    }
    return self;
}

- (NSArray<NSString *> *)toggleTitles {
    return @[
        @"ВХ сквозь стены (X-Ray)",
        @"Видеть невидимок (Ghost)",
        @"ESP рамки игроков",
        @"ESP линии к целям",
        @"Aimbot (Магнит в FOV)",
        @"Только по кн. AIM (иначе Авто)",
        @"Инверсия Y (Вверх/Вниз)",
        @"Инверсия X (Влево/Вправо)",
        @"Снайперский прицел",
        @"Цвет врагов (Chams)",
        @"Широкий обзор (Wide FOV)"
    ];
}

- (NSArray<NSString *> *)toggleKeys {
    return @[
        @"MCv3_wh", @"MCv3_invis", @"MCv3_box", @"MCv3_lines",
        @"MCv3_aim", @"MCv3_aimHold", @"MCv3_invY", @"MCv3_invX",
        @"MCv3_cross", @"MCv3_chams", @"MCv3_fov"
    ];
}

- (void)loadCfg {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray<NSString *> *keys = [self toggleKeys];
    for (int i = 0; i < MC_TOGGLE_COUNT; i++) {
        BOOL *fp = mcCfgFlagPtr(&gCfg, i);
        if (fp && [ud objectForKey:keys[i]] != nil) *fp = [ud boolForKey:keys[i]];
    }
    if ([ud objectForKey:@"MCv3_aimFovPx"])    gCfg.aimFovPx    = [ud floatForKey:@"MCv3_aimFovPx"];
    if ([ud objectForKey:@"MCv3_aimGain"])     gCfg.aimGain     = [ud floatForKey:@"MCv3_aimGain"];
    if ([ud objectForKey:@"MCv3_headWorldH"])  gCfg.headWorldH  = [ud floatForKey:@"MCv3_headWorldH"];
    if ([ud objectForKey:@"MCv3_minSelfDist"]) gCfg.minSelfDist = [ud floatForKey:@"MCv3_minSelfDist"];
}

- (void)saveCfg {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSArray<NSString *> *keys = [self toggleKeys];
    for (int i = 0; i < MC_TOGGLE_COUNT; i++) {
        BOOL *fp = mcCfgFlagPtr(&gCfg, i);
        if (fp) [ud setBool:*fp forKey:keys[i]];
    }
    [ud setFloat:gCfg.aimFovPx    forKey:@"MCv3_aimFovPx"];
    [ud setFloat:gCfg.aimGain     forKey:@"MCv3_aimGain"];
    [ud setFloat:gCfg.headWorldH  forKey:@"MCv3_headWorldH"];
    [ud setFloat:gCfg.minSelfDist forKey:@"MCv3_minSelfDist"];
}

- (void)attachToWindow:(UIWindow *)win {
    if (self.overlay || !win) return;
    self.gameWin = win;
    self.overlay = [[MCPassView alloc] initWithFrame:win.bounds];
    self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [win addSubview:self.overlay];

    self.fovLayer = [CAShapeLayer layer];
    self.fovLayer.fillColor = UIColor.clearColor.CGColor;
    self.fovLayer.strokeColor = [UIColor colorWithRed:0.25 green:0.95 blue:1.0 alpha:0.45].CGColor;
    self.fovLayer.lineWidth = 1.5;
    [self.overlay.layer addSublayer:self.fovLayer];

    self.espLineLayer = [CAShapeLayer layer];
    self.espLineLayer.fillColor = UIColor.clearColor.CGColor;
    self.espLineLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.15 alpha:0.70].CGColor;
    self.espLineLayer.lineWidth = 1.3;
    [self.overlay.layer addSublayer:self.espLineLayer];

    self.espBoxLayer = [CAShapeLayer layer];
    self.espBoxLayer.fillColor = [UIColor colorWithRed:1.0 green:0.15 blue:0.20 alpha:0.12].CGColor;
    self.espBoxLayer.strokeColor = [UIColor colorWithRed:1.0 green:0.22 blue:0.25 alpha:0.95].CGColor;
    self.espBoxLayer.lineWidth = 2.0;
    [self.overlay.layer addSublayer:self.espBoxLayer];

    self.espHeadLayer = [CAShapeLayer layer];
    self.espHeadLayer.fillColor = [UIColor colorWithRed:0.20 green:1.0 blue:0.35 alpha:0.95].CGColor;
    self.espHeadLayer.strokeColor = UIColor.blackColor.CGColor;
    self.espHeadLayer.lineWidth = 1.0;
    [self.overlay.layer addSublayer:self.espHeadLayer];

    // Яркий зелёный луч захвата цели (сразу видно, на кого наводится аим!)
    self.lockLayer = [CAShapeLayer layer];
    self.lockLayer.fillColor = UIColor.clearColor.CGColor;
    self.lockLayer.strokeColor = [UIColor colorWithRed:0.15 green:1.0 blue:0.40 alpha:0.95].CGColor;
    self.lockLayer.lineWidth = 2.2;
    [self.overlay.layer addSublayer:self.lockLayer];

    self.crosshairLayer = [CAShapeLayer layer];
    self.crosshairLayer.fillColor = UIColor.clearColor.CGColor;
    self.crosshairLayer.strokeColor = [UIColor colorWithRed:0.20 green:1.0 blue:0.35 alpha:0.92].CGColor;
    self.crosshairLayer.lineWidth = 1.6;
    [self.overlay.layer addSublayer:self.crosshairLayer];

    self.menuBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    self.menuBtn.frame = CGRectMake(16, 40, 62, 30);
    [self.menuBtn setTitle:@"MC v3" forState:UIControlStateNormal];
    [self.menuBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.menuBtn.titleLabel.font = [UIFont boldSystemFontOfSize:12.0];
    self.menuBtn.backgroundColor = [UIColor colorWithRed:0.42 green:0.22 blue:0.86 alpha:0.94];
    self.menuBtn.layer.cornerRadius = 15;
    self.menuBtn.layer.borderWidth = 1.4;
    self.menuBtn.layer.borderColor = [UIColor colorWithRed:0.75 green:0.62 blue:1.0 alpha:0.9].CGColor;
    [self.menuBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.menuBtn addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(onDragBtn:)]];
    [self.overlay addSubview:self.menuBtn];

    self.hudLbl = [[UILabel alloc] initWithFrame:CGRectMake(84, 44, 260, 22)];
    self.hudLbl.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.78];
    self.hudLbl.textColor = [UIColor colorWithRed:0.55 green:1.0 blue:0.65 alpha:1.0];
    self.hudLbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    self.hudLbl.textAlignment = NSTextAlignmentCenter;
    self.hudLbl.layer.cornerRadius = 6;
    self.hudLbl.clipsToBounds = YES;
    self.hudLbl.text = [NSString stringWithFormat:@"MC v3 | GL:%d | АИМ АВТО", gGL.hookedCount];
    [self.overlay addSubview:self.hudLbl];

    // Кнопка удержания AIM — БЕЗ UIPanGestureRecognizer (никогда не отменяется при движении пальца!)
    self.aimHoldBtn = [UIButton buttonWithType:UIButtonTypeCustom];
    self.aimHoldBtn.frame = CGRectMake(24, 140, 58, 58);
    [self.aimHoldBtn setTitle:@"AIM" forState:UIControlStateNormal];
    [self.aimHoldBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.aimHoldBtn.titleLabel.font = [UIFont boldSystemFontOfSize:13.5];
    self.aimHoldBtn.backgroundColor = [UIColor colorWithRed:0.92 green:0.18 blue:0.22 alpha:0.80];
    self.aimHoldBtn.layer.cornerRadius = 29;
    self.aimHoldBtn.layer.borderWidth = 2.0;
    self.aimHoldBtn.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.75].CGColor;
    [self.aimHoldBtn addTarget:self action:@selector(onAimDown) forControlEvents:UIControlEventTouchDown];
    [self.aimHoldBtn addTarget:self action:@selector(onAimUp) forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel)];
    [self.overlay addSubview:self.aimHoldBtn];

    CGFloat pW = 296.0;
    CGFloat maxH = fmin(win.bounds.size.height - 92.0, 340.0);
    if (maxH < 210.0) maxH = 210.0;
    self.menuPanel = [[UIView alloc] initWithFrame:CGRectMake(14, 76, pW, maxH)];
    self.menuPanel.backgroundColor = [UIColor colorWithRed:0.06 green:0.07 blue:0.11 alpha:0.95];
    self.menuPanel.layer.cornerRadius = 12;
    self.menuPanel.layer.borderWidth = 1.4;
    self.menuPanel.layer.borderColor = [UIColor colorWithRed:0.46 green:0.32 blue:0.90 alpha:0.9].CGColor;
    self.menuPanel.hidden = YES;
    [self.overlay addSubview:self.menuPanel];

    UILabel *hdr = [[UILabel alloc] initWithFrame:CGRectMake(8, 5, pW - 16, 20)];
    hdr.text = @"MILKCHOCO GOD MENU v3 (AIM FIX)";
    hdr.textColor = [UIColor colorWithRed:0.78 green:0.84 blue:1.0 alpha:1.0];
    hdr.font = [UIFont boldSystemFontOfSize:11.0];
    hdr.textAlignment = NSTextAlignmentCenter;
    [self.menuPanel addSubview:hdr];

    UIScrollView *scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 27, pW, maxH - 63)];
    scroll.showsVerticalScrollIndicator = YES;
    [self.menuPanel addSubview:scroll];

    for (int i = 0; i < MC_TOGGLE_COUNT; i++) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(8, 2 + i * 27, pW - 16, 23);
        b.tag = i;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
        b.titleLabel.font = [UIFont monospacedSystemFontOfSize:10.0 weight:UIFontWeightSemibold];
        b.titleLabel.adjustsFontSizeToFitWidth = YES;
        b.layer.cornerRadius = 7;
        b.layer.borderWidth = 1.0;
        [b addTarget:self action:@selector(onTapToggle:) forControlEvents:UIControlEventTouchUpInside];
        [scroll addSubview:b];
        [self.toggleBtns addObject:b];
    }

    CGFloat sy = 6 + MC_TOGGLE_COUNT * 27;
    self.fovValLbl  = [self addSliderIn:scroll title:@"FOV"    y:sy      min:50 max:240 val:gCfg.aimFovPx         sel:@selector(onFovSlider:)  width:pW];
    self.gainValLbl = [self addSliderIn:scroll title:@"Сила"   y:sy + 28 min:6  max:50  val:gCfg.aimGain * 100.0f sel:@selector(onGainSlider:) width:pW];
    self.headValLbl = [self addSliderIn:scroll title:@"Голова" y:sy + 56 min:2  max:35  val:gCfg.headWorldH * 10  sel:@selector(onHeadSlider:) width:pW];
    self.distValLbl = [self addSliderIn:scroll title:@"Отсеч"  y:sy + 84 min:10 max:200 val:gCfg.minSelfDist * 10 sel:@selector(onDistSlider:) width:pW];
    scroll.contentSize = CGSizeMake(pW, sy + 118);

    CGFloat by = maxH - 33;
    UIButton *logBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    logBtn.frame = CGRectMake(8, by, 136, 26);
    [logBtn setTitle:@"GL LOG (1 кадр)" forState:UIControlStateNormal];
    [logBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    logBtn.titleLabel.font = [UIFont boldSystemFontOfSize:10.2];
    logBtn.backgroundColor = [UIColor colorWithRed:0.14 green:0.50 blue:0.86 alpha:0.95];
    logBtn.layer.cornerRadius = 7;
    [logBtn addTarget:self action:@selector(onTapGLLog) forControlEvents:UIControlEventTouchUpInside];
    [self.menuPanel addSubview:logBtn];

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(pW - 144, by, 136, 26);
    [closeBtn setTitle:@"Свернуть ✕" forState:UIControlStateNormal];
    [closeBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont boldSystemFontOfSize:10.2];
    closeBtn.backgroundColor = [UIColor colorWithWhite:0.22 alpha:0.95];
    closeBtn.layer.cornerRadius = 7;
    [closeBtn addTarget:self action:@selector(toggleMenu) forControlEvents:UIControlEventTouchUpInside];
    [self.menuPanel addSubview:closeBtn];

    [self refreshUI];

    self.displayLink = [CADisplayLink displayLinkWithTarget:self selector:@selector(onFrameTick)];
    [self.displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (UILabel *)addSliderIn:(UIView *)parent title:(NSString *)title y:(CGFloat)y min:(float)mn max:(float)mx val:(float)v sel:(SEL)sel width:(CGFloat)pW {
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(8, y, 92, 24)];
    lbl.textColor = [UIColor colorWithWhite:0.88 alpha:1.0];
    lbl.font = [UIFont monospacedSystemFontOfSize:9.5 weight:UIFontWeightMedium];
    lbl.text = [NSString stringWithFormat:@"%@: %.0f", title, v];
    [parent addSubview:lbl];

    UISlider *sl = [[UISlider alloc] initWithFrame:CGRectMake(102, y, pW - 112, 24)];
    sl.minimumValue = mn; sl.maximumValue = mx; sl.value = v;
    sl.minimumTrackTintColor = [UIColor colorWithRed:0.35 green:0.82 blue:1.0 alpha:1.0];
    [sl addTarget:self action:sel forControlEvents:UIControlEventValueChanged];
    [parent addSubview:sl];
    return lbl;
}

- (void)onFovSlider:(UISlider *)s  { gCfg.aimFovPx = s.value; self.fovValLbl.text = [NSString stringWithFormat:@"FOV: %.0f", gCfg.aimFovPx]; [self saveCfg]; }
- (void)onGainSlider:(UISlider *)s { gCfg.aimGain = s.value / 100.0f; self.gainValLbl.text = [NSString stringWithFormat:@"Сила: %.0f", s.value]; [self saveCfg]; }
- (void)onHeadSlider:(UISlider *)s { gCfg.headWorldH = s.value / 10.0f; self.headValLbl.text = [NSString stringWithFormat:@"Голова: %.1f", gCfg.headWorldH]; [self saveCfg]; }
- (void)onDistSlider:(UISlider *)s { gCfg.minSelfDist = s.value / 10.0f; self.distValLbl.text = [NSString stringWithFormat:@"Отсеч: %.1f", gCfg.minSelfDist]; [self saveCfg]; }

- (void)refreshUI {
    NSArray<NSString *> *titles = [self toggleTitles];
    for (int i = 0; i < MC_TOGGLE_COUNT; i++) {
        UIButton *b = self.toggleBtns[i];
        BOOL *fp = mcCfgFlagPtr(&gCfg, i);
        BOOL on = fp ? *fp : NO;
        NSString *txt = [NSString stringWithFormat:@"%@  %@", on ? @"● ВКЛ |" : @"○ ВЫКЛ|", titles[i]];
        [b setTitle:txt forState:UIControlStateNormal];
        if (on) {
            [b setTitleColor:[UIColor colorWithRed:0.86 green:1.0 blue:0.88 alpha:1.0] forState:UIControlStateNormal];
            b.backgroundColor = [UIColor colorWithRed:0.08 green:0.34 blue:0.17 alpha:0.92];
            b.layer.borderColor = [UIColor colorWithRed:0.25 green:0.88 blue:0.42 alpha:0.8].CGColor;
        } else {
            [b setTitleColor:[UIColor colorWithWhite:0.72 alpha:1.0] forState:UIControlStateNormal];
            b.backgroundColor = [UIColor colorWithRed:0.20 green:0.10 blue:0.12 alpha:0.86];
            b.layer.borderColor = [UIColor colorWithRed:0.60 green:0.22 blue:0.25 alpha:0.6].CGColor;
        }
    }
    self.aimHoldBtn.hidden = !(gCfg.aimbot && gCfg.aimHoldMode);
}

- (void)toggleMenu {
    self.menuPanel.hidden = !self.menuPanel.hidden;
    if (!self.menuPanel.hidden) [self refreshUI];
}

- (void)onTapToggle:(UIButton *)sender {
    int idx = (int)sender.tag;
    BOOL *fp = mcCfgFlagPtr(&gCfg, idx);
    if (!fp) return;
    *fp = !(*fp);
    [self saveCfg];
    [self refreshUI];
}

- (void)onDragBtn:(UIPanGestureRecognizer *)g {
    UIView *v = g.view;
    if (!v || !self.overlay) return;
    CGPoint tr = [g translationInView:self.overlay];
    CGPoint nc = CGPointMake(v.center.x + tr.x, v.center.y + tr.y);
    CGRect b = self.overlay.bounds;
    if (nc.x < 32) nc.x = 32;
    if (nc.x > b.size.width - 32) nc.x = b.size.width - 32;
    if (nc.y < 36) nc.y = 36;
    if (nc.y > b.size.height - 36) nc.y = b.size.height - 36;
    v.center = nc;
    [g setTranslation:CGPointZero inView:self.overlay];
}

- (void)onAimDown {
    self.aimHeld = YES;
    self.hasLockedTarget = NO;
    self.aimHoldBtn.backgroundColor = [UIColor colorWithRed:0.15 green:0.88 blue:0.35 alpha:0.95];
}
- (void)onAimUp {
    self.aimHeld = NO;
    self.hasLockedTarget = NO;
    self.aimHoldBtn.backgroundColor = [UIColor colorWithRed:0.92 green:0.18 blue:0.22 alpha:0.80];
    [self endVirtualAimTouch];
}

// Отслеживаем реальный палец на правой половине экрана, чтобы магнитить его напрямую!
- (void)recordTouch:(UIEvent *)ev window:(UIWindow *)win {
    if (!self.overlay || !win) return;
    CGFloat halfW = win.bounds.size.width * 0.44;
    for (UITouch *t in [ev touchesForWindow:win]) {
        if ([t isKindOfClass:[MCFakeTouch class]]) continue;
        if (t.view && ![t.view isDescendantOfView:self.overlay]) {
            self.gameWin = win;
            self.gameView = t.view;
            gBiasTargetView = t.view;

            if (t.phase == UITouchPhaseBegan) {
                CGPoint lp = ((CGPoint (*)(id, SEL, UIView *))gOrigTouchLocation)(t, @selector(locationInView:), win);
                if (lp.x >= halfW) {
                    [self endVirtualAimTouch];
                    gRealCamTouch = t;
                    gRealTouchBias = CGPointZero;
                    gRealTouchPrevBias = CGPointZero;
                }
            } else if (t == gRealCamTouch && (t.phase == UITouchPhaseEnded || t.phase == UITouchPhaseCancelled)) {
                gRealCamTouch = nil;
                gRealTouchBias = CGPointZero;
                gRealTouchPrevBias = CGPointZero;
            }
        }
    }
}

- (UIView *)findGameView {
    if (self.gameView && self.gameView.window == self.gameWin && ![self.gameView isDescendantOfView:self.overlay]) {
        return self.gameView;
    }
    NSMutableArray<UIView *> *st = [NSMutableArray array];
    if (self.gameWin) [st addObject:self.gameWin];
    UIView *best = nil; CGFloat bestArea = 0;
    while (st.count > 0) {
        UIView *v = st.lastObject; [st removeLastObject];
        if (v == self.overlay || [v isDescendantOfView:self.overlay] || v.hidden || v.alpha < 0.01) continue;
        NSString *cn = NSStringFromClass([v class]);
        if ([cn containsString:@"CCEAGL"] || [cn containsString:@"EAGL"] || [cn containsString:@"GLView"]) {
            self.gameView = v;
            gBiasTargetView = v;
            return v;
        }
        if (v != self.gameWin && v.userInteractionEnabled) {
            CGFloat a = v.bounds.size.width * v.bounds.size.height;
            if (a > bestArea) { bestArea = a; best = v; }
        }
        for (UIView *sub in v.subviews) [st addObject:sub];
    }
    UIView *res = best ?: self.gameWin.rootViewController.view;
    if (res) { self.gameView = res; gBiasTargetView = res; }
    return res;
}

// Возвращает режим наводки: 0=стоим, 1=магнит реального пальца, 2=виртуальный свайп
- (int)steerCameraByDX:(CGFloat)dx dy:(CGFloat)dy {
    UIView *tv = [self findGameView];
    if (!tv || !self.gameWin) return 0;

    CGFloat xSign = gCfg.invertX ? -1.0 : 1.0;
    CGFloat ySign = gCfg.invertY ? -1.0 : 1.0;

    CGFloat stepX = (fabs(dx) > 5.0) ? (dx * xSign * (CGFloat)gCfg.aimGain) : 0.0;
    CGFloat stepY = (fabs(dy) > 5.0) ? (dy * ySign * (CGFloat)gCfg.aimGain) : 0.0;
    if (fabs(stepX) < 0.45 && fabs(stepY) < 0.45) return 0;

    CGFloat maxStep = 15.0;
    CGFloat mag = hypot(stepX, stepY);
    if (mag > maxStep) { stepX *= maxStep / mag; stepY *= maxStep / mag; }

    NSTimeInterval now = CACurrentMediaTime();

    // РЕЖИМ A: Игрок держит свой правый палец на экране -> магнитим ЕГО ЖЕ касание (100% работает во время боя!)
    UITouch *rt = gRealCamTouch;
    if (rt && (rt.phase == UITouchPhaseBegan || rt.phase == UITouchPhaseMoved || rt.phase == UITouchPhaseStationary)) {
        [self endVirtualAimTouch];
        gBiasTargetView = tv;
        gRealTouchPrevBias = gRealTouchBias;
        gRealTouchBias.x += stepX;
        gRealTouchBias.y += stepY;
        NSSet *set = [NSSet setWithObject:rt];
        MCFakeEvent *ev = [MCFakeEvent new]; ev.mcTouches = set; ev.mcTime = now;
        [tv touchesMoved:set withEvent:ev];
        gRealTouchPrevBias = gRealTouchBias;
        return 1;
    }

    // РЕЖИМ B: Правый палец отпущен -> плавный виртуальный свайп в пустой верхней-правой зоне камеры
    CGRect b = self.gameWin.bounds;
    CGPoint base = CGPointMake(b.size.width * 0.62, b.size.height * 0.34);

    if (!self.aimTouchActive || !self.aimTouch) {
        MCFakeTouch *t = [MCFakeTouch new];
        t.mcWin = self.gameWin; t.mcView = tv;
        t.mcLoc = base; t.mcPrev = base;
        t.mcPhase = UITouchPhaseBegan; t.mcTime = now;
        NSSet *set = [NSSet setWithObject:t];
        MCFakeEvent *ev = [MCFakeEvent new]; ev.mcTouches = set; ev.mcTime = now;
        [tv touchesBegan:set withEvent:ev];
        self.aimTouch = t;
        self.aimTouchActive = YES;
    }

    MCFakeTouch *t = self.aimTouch;
    CGPoint next = CGPointMake(t.mcLoc.x + stepX, t.mcLoc.y + stepY);
    if (next.x < b.size.width * 0.45 || next.x > b.size.width - 24 || next.y < 36 || next.y > b.size.height - 36) {
        [self endVirtualAimTouch];
        return 2;
    }
    t.mcPrev = t.mcLoc;
    t.mcLoc = next;
    t.mcPhase = UITouchPhaseMoved;
    t.mcTime = now + 0.001;
    NSSet *set = [NSSet setWithObject:t];
    MCFakeEvent *ev = [MCFakeEvent new]; ev.mcTouches = set; ev.mcTime = t.mcTime;
    [tv touchesMoved:set withEvent:ev];
    return 2;
}

- (void)endVirtualAimTouch {
    if (!self.aimTouchActive || !self.aimTouch) return;
    UIView *tv = self.aimTouch.mcView ?: [self findGameView];
    if (tv) {
        self.aimTouch.mcPhase = UITouchPhaseEnded;
        self.aimTouch.mcTime = CACurrentMediaTime();
        NSSet *set = [NSSet setWithObject:self.aimTouch];
        MCFakeEvent *ev = [MCFakeEvent new]; ev.mcTouches = set; ev.mcTime = self.aimTouch.mcTime;
        [tv touchesEnded:set withEvent:ev];
    }
    self.aimTouchActive = NO;
    self.aimTouch = nil;
}

- (UIViewController *)topVC {
    UIViewController *vc = self.gameWin.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)onTapGLLog {
    NSString *outPath = [NSTemporaryDirectory() stringByAppendingPathComponent:@"mc_gllog.txt"];
    snprintf(gLogPath, sizeof(gLogPath), "%s", outPath.UTF8String);
    gLogCaptureState = 1;
    self.hudLbl.text = @"Записываю 1 кадр GL...";

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (gLogCaptureState != 3) {
            FILE *fp = fopen(outPath.UTF8String, "w");
            if (fp) {
                fprintf(fp, "=== MC GL LOG TIMEOUT ===\nHooked=%d TotalDraws=%u SkinnedDraws=%u Progs=%d\n",
                        gGL.hookedCount, gTotalDraws, gSkinnedDraws, gProgCount);
                fclose(fp);
            }
        }
        gLogCaptureState = 0;
        self.hudLbl.text = @"GL LOG готов!";
        if ([[NSFileManager defaultManager] fileExistsAtPath:outPath]) {
            NSURL *url = [NSURL fileURLWithPath:outPath];
            UIActivityViewController *avc = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
            UIViewController *vc = [self topVC];
            if (avc.popoverPresentationController) {
                avc.popoverPresentationController.sourceView = self.menuBtn;
                avc.popoverPresentationController.sourceRect = self.menuBtn.bounds;
            }
            if (vc) [vc presentViewController:avc animated:YES completion:nil];
        }
    });
}

- (void)onFrameTick {
    if (!self.overlay) return;
    CGRect b = self.overlay.bounds;
    CGFloat W = b.size.width, H = b.size.height;
    CGFloat cx = W * 0.5, cy = H * 0.5;

    // Снайперский крестик в центре
    if (gCfg.crosshair) {
        UIBezierPath *cp = [UIBezierPath bezierPath];
        [cp moveToPoint:CGPointMake(cx - 8, cy)]; [cp addLineToPoint:CGPointMake(cx - 2.5, cy)];
        [cp moveToPoint:CGPointMake(cx + 2.5, cy)]; [cp addLineToPoint:CGPointMake(cx + 8, cy)];
        [cp moveToPoint:CGPointMake(cx, cy - 8)]; [cp addLineToPoint:CGPointMake(cx, cy - 2.5)];
        [cp moveToPoint:CGPointMake(cx, cy + 2.5)]; [cp addLineToPoint:CGPointMake(cx, cy + 8)];
        self.crosshairLayer.path = cp.CGPath;
    } else {
        self.crosshairLayer.path = NULL;
    }

    MCTarget localT[MAX_TARGETS];
    int nT = 0;
    pthread_mutex_lock(&gTargetLock);
    nT = gFrameCount;
    if (nT > MAX_TARGETS) nT = MAX_TARGETS;
    if (nT > 0) memcpy(localT, gFrameTargets, (size_t)nT * sizeof(MCTarget));
    pthread_mutex_unlock(&gTargetLock);

    UIBezierPath *boxP = [UIBezierPath bezierPath];
    UIBezierPath *lineP = [UIBezierPath bezierPath];
    UIBezierPath *headP = [UIBezierPath bezierPath];

    int validTargets = 0;
    int bestIdx = -1;
    CGFloat bestScore = 1e9;
    CGFloat rawTX = cx, rawTY = cy;

    for (int i = 0; i < nT; i++) {
        if (localT[i].isSelfCandidate) continue;
        CGFloat hx = (CGFloat)localT[i].aimX * W;
        CGFloat hy = (CGFloat)localT[i].aimY * H;
        CGFloat fy = (CGFloat)localT[i].feetY * H;

        if (hx < 8.0 || hx > W - 8.0 || hy < 8.0 || hy > H - 8.0) continue;
        validTargets++;

        CGFloat bh = fabs(fy - hy);
        if (bh < 18.0) bh = 18.0;
        if (bh > H * 0.60) bh = H * 0.60;
        CGFloat bw = bh * 0.56;
        CGFloat topY = fmin(hy, fy);

        if (gCfg.espBox) {
            [boxP appendPath:[UIBezierPath bezierPathWithRect:CGRectMake(hx - bw * 0.5, topY - 4.0, bw, bh + 8.0)]];
            [headP appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(hx - 4.0, hy - 4.0, 8.0, 8.0)]];
        }
        if (gCfg.espLines) {
            [lineP moveToPoint:CGPointMake(cx, 0.0)];
            [lineP addLineToPoint:CGPointMake(hx, hy)];
        }

        CGFloat err = hypot(hx - cx, hy - cy);
        if (err <= (CGFloat)gCfg.aimFovPx) {
            CGFloat sc = err;
            if (self.hasLockedTarget && hypot(hx - self.smoothedTarget.x, hy - self.smoothedTarget.y) < 55.0) {
                sc *= 0.45;
            }
            if (sc < bestScore) {
                bestScore = sc;
                bestIdx = i;
                rawTX = hx;
                rawTY = hy;
            }
        }
    }

    self.espBoxLayer.path = gCfg.espBox ? boxP.CGPath : NULL;
    self.espHeadLayer.path = gCfg.espBox ? headP.CGPath : NULL;
    self.espLineLayer.path = gCfg.espLines ? lineP.CGPath : NULL;

    BOOL shouldAim = gCfg.aimbot && (!gCfg.aimHoldMode || self.aimHeld) && self.menuPanel.hidden;
    int steerMode = 0;

    if (shouldAim && bestIdx >= 0) {
        if (!self.hasLockedTarget) {
            self.smoothedTarget = CGPointMake(rawTX, rawTY);
            self.hasLockedTarget = YES;
        } else {
            self.smoothedTarget = CGPointMake(
                self.smoothedTarget.x * 0.52 + rawTX * 0.48,
                self.smoothedTarget.y * 0.52 + rawTY * 0.48
            );
        }

        CGFloat dx = self.smoothedTarget.x - cx;
        CGFloat dy = self.smoothedTarget.y - cy;
        steerMode = [self steerCameraByDX:dx dy:dy];

        // Визуальный луч и кольцо захвата на голове цели
        UIBezierPath *lp = [UIBezierPath bezierPath];
        [lp moveToPoint:CGPointMake(cx, cy)];
        [lp addLineToPoint:self.smoothedTarget];
        [lp appendPath:[UIBezierPath bezierPathWithOvalInRect:CGRectMake(self.smoothedTarget.x - 9, self.smoothedTarget.y - 9, 18, 18)]];
        self.lockLayer.path = lp.CGPath;
        self.fovLayer.strokeColor = [UIColor colorWithRed:0.15 green:1.0 blue:0.40 alpha:0.85].CGColor;
    } else {
        self.hasLockedTarget = NO;
        self.lockLayer.path = NULL;
        self.fovLayer.strokeColor = [UIColor colorWithRed:0.25 green:0.95 blue:1.0 alpha:0.45].CGColor;
        if (self.aimTouchActive) [self endVirtualAimTouch];
    }

    if (gCfg.aimbot) {
        CGFloat r = (CGFloat)gCfg.aimFovPx;
        self.fovLayer.path = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(cx - r, cy - r, r * 2.0, r * 2.0)].CGPath;
    } else {
        self.fovLayer.path = NULL;
    }

    self.frameCounter++;
    if ((self.frameCounter % 15) == 0 && gLogCaptureState == 0) {
        const char *mStr = (steerMode == 1) ? "LOCK:ПАЛЕЦ" : ((steerMode == 2) ? "LOCK:АВТО" : (bestIdx >= 0 ? "ЦЕЛЬ" : "ПОИСК"));
        self.hudLbl.text = [NSString stringWithFormat:@"GL:%d | Враг:%d | %s", gGL.hookedCount, validTargets, mStr];
    }
}
@end

static void mc_swizzled_sendEvent(id self, SEL _cmd, UIEvent *e) {
    if (e.type == UIEventTypeTouches) [[MCCheatUI shared] recordTouch:e window:(UIWindow *)self];
    ((void (*)(id, SEL, UIEvent *))gOrigSendEvent)(self, _cmd, e);
}

static UIWindow *mcActiveWindow(void) {
    UIWindow *fb = nil;
    for (UIScene *s in [UIApplication sharedApplication].connectedScenes) {
        if (![s isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) { if (w.isKeyWindow) return w; if (!fb) fb = w; }
    }
    return fb;
}

__attribute__((constructor))
static void initMCCheat(void) {
    installGLESHooks();
    Method mSend = class_getInstanceMethod([UIWindow class], @selector(sendEvent:));
    if (mSend) gOrigSendEvent = method_setImplementation(mSend, (IMP)mc_swizzled_sendEvent);

    Method mLoc = class_getInstanceMethod([UITouch class], @selector(locationInView:));
    if (mLoc) gOrigTouchLocation = method_setImplementation(mLoc, (IMP)mc_swizzled_locationInView);

    Method mPrev = class_getInstanceMethod([UITouch class], @selector(previousLocationInView:));
    if (mPrev) gOrigTouchPrevLocation = method_setImplementation(mPrev, (IMP)mc_swizzled_prevLocationInView);

    dispatch_async(dispatch_get_main_queue(), ^{
        [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *tm) {
            UIWindow *w = mcActiveWindow();
            if (w) { [[MCCheatUI shared] attachToWindow:w]; [tm invalidate]; }
        }];
    });
}
