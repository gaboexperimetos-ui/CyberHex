#define _DEFAULT_SOURCE 1
#define _POSIX_C_SOURCE 200809L

#include "library.h"

#include <dirent.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>
#include <sys/stat.h>

/* Profundidad maxima del arbol: evita recursiones infinitas (symlinks). */
#define CH_MAX_DEPTH 48

typedef struct {
    char* path;
    uint64_t hash;
    uint64_t id_hash;
    long mtime;
    long size;
    /* Siguiente pista con el mismo `id_hash` (indice; -1 = fin). */
    int32_t next_id;
    int alive;
} track;

struct ch_library {
    track* items;
    int32_t count;
    int32_t cap;
    int32_t removed;
    int32_t deduped;
    /* Indice abierto (indices+1; 0 = libre) para que el escaneo no sea O(n^2). */
    int32_t* map;
    int32_t map_cap;
    /* Cubos por identidad normalizada: agrupan copias del mismo titulo sin
     * recorrer toda la biblioteca por cada archivo nuevo. */
    int32_t* id_buckets;
    int32_t id_bucket_cap;
};

/* Identidad de un directorio, para detectar ciclos al seguir symlinks. */
typedef struct {
    dev_t dev;
    ino_t ino;
} dir_id;

static uint64_t fnv1a(const char* s) {
    uint64_t h = 1469598103934665603ULL;
    for (; *s != '\0'; s++) {
        h ^= (uint64_t)(unsigned char)*s;
        h *= 1099511628211ULL;
    }
    return h;
}

static const char* default_exts[] = {
    ".flac", ".mp3", ".wav", ".ogg", ".opus", ".m4a", ".aac", ".alac",
    ".aiff", ".aif", ".wma", ".mpc", ".ape", ".wv", ".tta", ".dts",
};

static int has_audio_ext(const char* path, const char* const* exts, int32_t n) {
    const char* dot = strrchr(path, '.');
    if (!dot) return 0;
    for (int32_t i = 0; i < n; i++) {
        const char* e = exts[i];
        if (e[0] == '.') e++;
        const char* a = dot + 1;
        if (strcasecmp(a, e) == 0) return 1;
    }
    return 0;
}

static void map_insert(ch_library* lib, int32_t index) {
    if (lib->map_cap == 0) return;
    const uint32_t mask = (uint32_t)lib->map_cap - 1u;
    uint32_t pos = (uint32_t)lib->items[index].hash & mask;
    while (lib->map[pos] != 0) pos = (pos + 1) & mask;
    lib->map[pos] = index + 1;
}

static int map_grow(ch_library* lib, int32_t want) {
    int32_t cap = 64;
    while (cap < want) cap *= 2;
    if (cap <= lib->map_cap) return 0;
    int32_t* table = calloc((size_t)cap, sizeof(int32_t));
    if (table == NULL) return -1;
    free(lib->map);
    lib->map = table;
    lib->map_cap = cap;
    for (int32_t i = 0; i < lib->count; i++) map_insert(lib, i);
    return 0;
}

static void map_rebuild(ch_library* lib) {
    if (lib->map != NULL) {
        memset(lib->map, 0, (size_t)lib->map_cap * sizeof(int32_t));
    }
    for (int32_t i = 0; i < lib->count; i++) map_insert(lib, i);
}

/* Busca una ruta por hash; devuelve su indice o -1. */
static int32_t find_track(const ch_library* lib, const char* path, uint64_t hash) {
    if (lib->map_cap == 0) return -1;
    const uint32_t mask = (uint32_t)lib->map_cap - 1u;
    uint32_t pos = (uint32_t)hash & mask;
    for (int32_t probe = 0; probe < lib->map_cap; probe++) {
        const int32_t slot = lib->map[pos];
        if (slot == 0) return -1;
        const int32_t idx = slot - 1;
        if (lib->items[idx].hash == hash && strcmp(lib->items[idx].path, path) == 0) {
            return idx;
        }
        pos = (pos + 1) & mask;
    }
    return -1;
}

static void id_bucket_insert(ch_library* lib, int32_t index) {
    if (lib->id_bucket_cap == 0) return;
    const uint32_t mask = (uint32_t)lib->id_bucket_cap - 1u;
    const uint32_t bucket = (uint32_t)lib->items[index].id_hash & mask;
    lib->items[index].next_id = lib->id_buckets[bucket] - 1;
    lib->id_buckets[bucket] = index + 1;
}

static int id_map_grow(ch_library* lib, int32_t want) {
    int32_t cap = 64;
    while (cap < want) cap *= 2;
    if (cap <= lib->id_bucket_cap) return 0;
    int32_t* buckets = calloc((size_t)cap, sizeof(int32_t));
    if (buckets == NULL) return -1;
    free(lib->id_buckets);
    lib->id_buckets = buckets;
    lib->id_bucket_cap = cap;
    for (int32_t i = 0; i < lib->count; i++) lib->items[i].next_id = -1;
    for (int32_t i = 0; i < lib->count; i++) id_bucket_insert(lib, i);
    return 0;
}

static void id_rebuild(ch_library* lib) {
    if (lib->id_buckets != NULL) {
        memset(lib->id_buckets, 0,
               (size_t)lib->id_bucket_cap * sizeof(int32_t));
    }
    for (int32_t i = 0; i < lib->count; i++) lib->items[i].next_id = -1;
    for (int32_t i = 0; i < lib->count; i++) id_bucket_insert(lib, i);
}

/* Normaliza el titulo de una pista para detectar duplicados: basename sin
 * extension, minusculas, sin numero de pista inicial ("01 - ", "01.", ...). */
static void normalize_identity(const char* path, char* out, size_t cap) {
    if (!path || !out || cap == 0) { if (out && cap) out[0] = '\0'; return; }
    const char* base = strrchr(path, '/');
    base = base ? base + 1 : path;
    char tmp[512];
    size_t n = 0;
    for (const char* p = base; *p && n + 1 < sizeof tmp; p++) {
        if (*p == '.') break;
        tmp[n++] = (char)tolower((unsigned char)*p);
    }
    tmp[n] = '\0';
    size_t i = 0;
    while (i < n && (tmp[i] == ' ' || tmp[i] == '.' || tmp[i] == '-' || tmp[i] == '_')) i++;
    size_t j = i;
    while (j < n && tmp[j] >= '0' && tmp[j] <= '9') j++;
    if (j > i && (j == n || tmp[j] == ' ' || tmp[j] == '.' || tmp[j] == '-' || tmp[j] == '_')) i = j;
    while (i < n && (tmp[i] == ' ' || tmp[i] == '.' || tmp[i] == '-' || tmp[i] == '_')) i++;
    size_t k = 0;
    for (; i < n && k + 1 < cap; i++) out[k++] = tmp[i];
    out[k] = '\0';
}

static int same_identity(const char* a, const char* b) {
    char ia[256], ib[256];
    normalize_identity(a, ia, sizeof ia);
    normalize_identity(b, ib, sizeof ib);
    return ia[0] != '\0' && strcmp(ia, ib) == 0;
}

static uint64_t identity_hash(const char* path) {
    char id[256];
    normalize_identity(path, id, sizeof id);
    return fnv1a(id);
}

/* ¿Es la misma grabación? El nombre normalizado ayuda, pero por sí solo
 * confunde pistas distintas con títulos genéricos («Intro», «Tema 1») en
 * álbumes diferentes. Se exige además que pesen casi lo mismo (tolerancia del
 * 2 %, que cubre metadatos o un ripeo ligeramente distinto). Preferimos dejar
 * pasar un duplicado real antes que borrar música.
 *
 * Busca una copia ya vista con la misma identidad y casi el mismo tamaño.
 * Recorre solo el cubo de esa identidad, no toda la biblioteca. */
static int32_t find_identity_dup(const ch_library* lib, const char* path,
                                 uint64_t id_hash, long size) {
    if (lib->id_bucket_cap == 0) return -1;
    const uint32_t mask = (uint32_t)lib->id_bucket_cap - 1u;
    int32_t idx = lib->id_buckets[(uint32_t)id_hash & mask] - 1;
    while (idx >= 0) {
        const track* t = &lib->items[idx];
        if (t->alive && t->id_hash == id_hash && same_identity(t->path, path)) {
            const long sa = t->size;
            const long sb = size;
            if (sa > 0 && sb > 0) {
                const long bigger = sa > sb ? sa : sb;
                const long diff = sa > sb ? sa - sb : sb - sa;
                if (diff * 100 <= bigger * 2) return idx;
            }
        }
        idx = t->next_id;
    }
    return -1;
}

static int append_track(ch_library* lib, const char* path, uint64_t hash,
                        uint64_t id_hash, long mtime, long size) {
    if (lib->count == lib->cap) {
        int32_t next = lib->cap ? lib->cap * 2 : 256;
        track* grown = realloc(lib->items, (size_t)next * sizeof(track));
        if (!grown) return -1;
        lib->items = grown;
        lib->cap = next;
    }
    /* Mantener el indice por debajo del 50% de carga. */
    if (lib->count * 2 + 8 > lib->map_cap) {
        if (map_grow(lib, (lib->count + 1) * 4) != 0) return -1;
    }
    if (lib->count * 2 + 8 > lib->id_bucket_cap) {
        if (id_map_grow(lib, (lib->count + 1) * 4) != 0) return -1;
    }
    char* copy = strdup(path);
    if (!copy) return -1;
    lib->items[lib->count].path = copy;
    lib->items[lib->count].hash = hash;
    lib->items[lib->count].id_hash = id_hash;
    lib->items[lib->count].mtime = mtime;
    lib->items[lib->count].size = size;
    lib->items[lib->count].next_id = -1;
    lib->items[lib->count].alive = 1;
    map_insert(lib, lib->count);
    id_bucket_insert(lib, lib->count);
    lib->count++;
    return 0;
}

/* Registra un archivo de audio ya identificado como regular. Se le pasa el
 * `stat` porque el llamador ya lo hizo para conocer tamaño y fecha. */
static void add_audio_file(ch_library* lib, const char* path,
                           const struct stat* st, int* added) {
    const uint64_t hash = fnv1a(path);
    const uint64_t id_hash = identity_hash(path);
    const long size = (long)st->st_size;
    const int32_t idx = find_track(lib, path, hash);
    if (idx >= 0) {
        lib->items[idx].mtime = (long)st->st_mtime;
        lib->items[idx].size = size;
        lib->items[idx].alive = 1;
        return;
    }
    /* Dedupe por identidad: mismo titulo normalizado y casi el mismo tamano
     * (dos copias reales). Entre copias nos quedamos con la de mayor tamano,
     * proxy de calidad. */
    const int32_t dup = find_identity_dup(lib, path, id_hash, size);
    if (dup >= 0) {
        const long size_dup = lib->items[dup].size;
        if (size > size_dup) {
            free(lib->items[dup].path);
            lib->items[dup].path = strdup(path);
            lib->items[dup].hash = hash;
            lib->items[dup].id_hash = id_hash;
            lib->items[dup].mtime = (long)st->st_mtime;
            lib->items[dup].size = size;
            lib->items[dup].alive = 1;
        } else {
            lib->items[dup].alive = 1;
        }
        lib->deduped++;
    } else if (append_track(lib, path, hash, id_hash,
                            (long)st->st_mtime, size) == 0) {
        (*added)++;
    }
}

static void scan_dir(ch_library* lib, const char* dir, dir_id* ancestors, int depth,
                     const char* const* exts, int32_t n, int* added) {
    if (depth >= CH_MAX_DEPTH) return;

    struct stat self;
    if (stat(dir, &self) != 0 || !S_ISDIR(self.st_mode)) return;
    /* Si este directorio ya esta en la cadena de padres, hay un ciclo. */
    for (int i = 0; i < depth; i++) {
        if (ancestors[i].dev == self.st_dev && ancestors[i].ino == self.st_ino) return;
    }
    ancestors[depth].dev = self.st_dev;
    ancestors[depth].ino = self.st_ino;

    DIR* d = opendir(dir);
    if (!d) return;
    struct dirent* ent;
    char sub[4096];
    while ((ent = readdir(d)) != NULL) {
        if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) continue;
        const int written = snprintf(sub, sizeof sub, "%s/%s", dir, ent->d_name);
        if (written < 0 || (size_t)written >= sizeof sub) continue; /* ruta truncada */

        /* `d_type` evita un `stat` por entrada en el almacenamiento emulado,
         * que es lo que hacía lento recorrer todo el teléfono. Solo se pide
         * `stat` a los archivos de audio (para tamaño y fecha) y a las
         * entradas sin tipo conocido (o enlaces). */
        const unsigned char type = ent->d_type;
        if (type == DT_DIR) {
            scan_dir(lib, sub, ancestors, depth + 1, exts, n, added);
        } else if (type == DT_REG) {
            if (!has_audio_ext(sub, exts, n)) continue;
            struct stat st;
            if (stat(sub, &st) != 0) continue;
            add_audio_file(lib, sub, &st, added);
        } else if (type == DT_UNKNOWN || type == DT_LNK) {
            struct stat st;
            if (stat(sub, &st) != 0) continue;
            if (S_ISDIR(st.st_mode)) {
                scan_dir(lib, sub, ancestors, depth + 1, exts, n, added);
            } else if (S_ISREG(st.st_mode) && has_audio_ext(sub, exts, n)) {
                add_audio_file(lib, sub, &st, added);
            }
        }
    }
    closedir(d);
}

ch_library* c_lib_create(void) {
    return calloc(1, sizeof(ch_library));
}

void c_lib_destroy(ch_library* lib) {
    if (!lib) return;
    for (int32_t i = 0; i < lib->count; i++) free(lib->items[i].path);
    free(lib->items);
    free(lib->map);
    free(lib->id_buckets);
    free(lib);
}

int32_t c_lib_scan(ch_library* lib, const char* root,
                        const char* const* extensions, int32_t ext_count) {
    if (!lib || !root) return -1;
    struct stat st;
    if (stat(root, &st) != 0 || !S_ISDIR(st.st_mode)) return -1;

    const char* const* exts = extensions;
    int32_t n = ext_count;
    if (!exts || n <= 0) {
        exts = default_exts;
        n = (int32_t)(sizeof default_exts / sizeof default_exts[0]);
    }

    /* Marcar todos como no vistos; se reactivan los que sigan existiendo. */
    for (int32_t i = 0; i < lib->count; i++) lib->items[i].alive = 0;
    lib->deduped = 0;

    dir_id ancestors[CH_MAX_DEPTH];
    int added = 0;
    scan_dir(lib, root, ancestors, 0, exts, n, &added);

    /* Compactar: eliminar los que no se vieron y contar los nuevos reales. */
    int32_t w = 0;
    int32_t removed = 0;
    for (int32_t i = 0; i < lib->count; i++) {
        if (!lib->items[i].alive) {
            free(lib->items[i].path);
            removed++;
            continue;
        }
        if (w != i) lib->items[w] = lib->items[i];
        w++;
    }
    lib->count = w;
    lib->removed = removed;
    map_rebuild(lib);
    id_rebuild(lib);
    return added;
}

int32_t c_lib_count(const ch_library* lib) {
    return lib ? lib->count : 0;
}

const char* c_lib_path(const ch_library* lib, int32_t index) {
    if (!lib || index < 0 || index >= lib->count) return NULL;
    return lib->items[index].path;
}

int32_t c_lib_removed(const ch_library* lib) {
    return lib ? lib->removed : 0;
}

int32_t c_lib_deduped(const ch_library* lib) {
    return lib ? lib->deduped : 0;
}
/* Busca rutas que contengan `needle` (case-insensitive). Devuelve un buffer
 * con los indices (int32) encontrados y escribe el numero en `count_out`.
 * El buffer se libera con ch_file_free(). NULL si no hay coincidencias. */
int32_t* c_lib_search(const ch_library* lib, const char* needle, int32_t* count_out) {
    if (count_out) *count_out = 0;
    if (!lib || !needle || needle[0] == '\0') return NULL;

    int32_t cap = 16, n = 0;
    int32_t* out = malloc((size_t)cap * sizeof(int32_t));
    if (!out) return NULL;

    for (int32_t i = 0; i < lib->count; i++) {
        const char* p = lib->items[i].path;
        /* substring case-insensitive */
        const char* hay = p;
        size_t nl = strlen(needle);
        int match = 0;
        for (; *hay && !match; hay++) {
            size_t k = 0;
            while (k < nl && hay[k] &&
                   tolower((unsigned char)hay[k]) == tolower((unsigned char)needle[k])) {
                k++;
            }
            if (k == nl) match = 1;
        }
        if (match) {
            if (n == cap) {
                int32_t next = cap * 2;
                int32_t* grown = realloc(out, (size_t)next * sizeof(int32_t));
                if (!grown) { free(out); return NULL; }
                out = grown;
                cap = next;
            }
            out[n++] = i;
        }
    }
    if (n == 0) { free(out); return NULL; }
    if (count_out) *count_out = n;
    return out;
}

int32_t c_lib_remove(ch_library* lib, const char* path) {
    if (!lib || !path) return 0;
    for (int32_t i = 0; i < lib->count; i++) {
        if (strcmp(lib->items[i].path, path) == 0) {
            free(lib->items[i].path);
            lib->items[i] = lib->items[lib->count - 1];
            lib->count--;
            return 1;
        }
    }
    return 0;
}
