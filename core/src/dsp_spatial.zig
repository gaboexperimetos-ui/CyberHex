//! Procesadores DSP del nucleo, en tiempo real y sin candados.
//!
//! Todo lo que suena aqui se ejecuta dentro del callback de audio: no se
//! reserva memoria, no se bloquea y todos los parametros viven en atomics
//! (`std.atomic.Value`) que la UI escribe desde otro hilo. Un parametro a medio
//! escribir nunca parte una muestra: los flotantes viajan como bits en un u32.
//!
//!  * `Spatial9D`: rotacion azimutal continua con ITD (retardo interaural de
//!    hasta 0.75 ms), ILD (diferencia de nivel) y sombra craneal (pasa-bajos en
//!    el oido que se aleja). Pensado para auriculares.
//!  * `StereoEnhancer`: matriz Mid/Side para el ancho (0 mono .. 2 ultra) y
//!    realce armonico de graves (`bass punch`) antes del limitador.
//!  * `VocalCut`: karaoke Mid/Side que atenua el centro por encima de ~130 Hz
//!    y deja intactos los subgraves, para no matar el ritmo.
//!
//! Mantiene el contrato §8.2: 48 kHz estereo fijos, nada de remuestrear.

const std = @import("std");

/// Frecuencia de trabajo del motor (§8.2: fija, no se negocia).
pub const SAMPLE_RATE: f32 = 48000;

/// Retardo interaural maximo: 0.75 ms a 48 kHz.
pub const ITD_MAX_FRAMES: usize = 36;

/// Corte del pasa-bajos de sombra craneal (oido opuesto).
pub const SHADOW_HZ: f32 = 3000;

/// Corte del separador del karaoke: por encima se atenua el centro.
pub const VOCAL_CUT_HZ: f32 = 130;
/// Por encima de esta frecuencia el karaoke deja pasar el centro (aire).
pub const VOCAL_AIR_HZ: f32 = 7000;

/// Ganancia de compensación del karaoke: quitar el centro deja la pista más
/// floja, así que se devuelve parte de esa energía para que no «baje todo».
pub const VOCAL_MAKEUP: f32 = 1.35;

/// Coro: número máximo de voces extra y tamaño de la línea de retardo.
pub const CHORUS_MAX_VOICES: usize = 4;
pub const CHORUS_BUFFER: usize = 4096; // ~85 ms a 48 kHz

/// Banda del realce de graves.
pub const BASS_HZ: f32 = 120;
pub const BASS_HP_HZ: f32 = 35;

/// Crossfeed Bauer: pasa-bajos de 700 Hz y retardo de 250 us en el camino cruzado.
pub const CROSSFEED_HZ: f32 = 700;
pub const CROSSFEED_DELAY_FRAMES: usize = 12; // 250 us a 48 kHz

/// Modo noche: umbral del compresor (RMS lineal, ~ -12 dBFS) y suavizado.
pub const NIGHT_THRESHOLD: f32 = 0.25;
pub const NIGHT_ATTACK_S: f32 = 0.002;
pub const NIGHT_RELEASE_S: f32 = 0.3;

pub const MIN_SPEED_HZ: f32 = 0.0;
pub const MAX_SPEED_HZ: f32 = 2.0;

inline fn onePole(hz: f32) f32 {
    return 1.0 - @exp(-2.0 * std.math.pi * hz / SAMPLE_RATE);
}

/// Biquad RBJ de segundo orden (Butterworth con Q = 1/√2).
///
/// El karaoke necesita un pasa-banda de verdad: `x - pasa-bajos` deja escapar
/// demasiada voz por el desfase del filtro de un polo.
const Biquad = struct {
    b0: f32 = 0,
    b1: f32 = 0,
    b2: f32 = 0,
    a1: f32 = 0,
    a2: f32 = 0,
    z1: f32 = 0,
    z2: f32 = 0,

    fn lowPass(fc: f32, fs: f32) Biquad {
        const w0 = 2.0 * std.math.pi * fc / fs;
        const cw = @cos(w0);
        const alpha = @sin(w0) / (2.0 * 0.70710678);
        const a0 = 1.0 + alpha;
        return .{
            .b0 = (1.0 - cw) * 0.5 / a0,
            .b1 = (1.0 - cw) / a0,
            .b2 = (1.0 - cw) * 0.5 / a0,
            .a1 = -2.0 * cw / a0,
            .a2 = (1.0 - alpha) / a0,
        };
    }

    fn highPass(fc: f32, fs: f32) Biquad {
        const w0 = 2.0 * std.math.pi * fc / fs;
        const cw = @cos(w0);
        const alpha = @sin(w0) / (2.0 * 0.70710678);
        const a0 = 1.0 + alpha;
        return .{
            .b0 = (1.0 + cw) * 0.5 / a0,
            .b1 = -(1.0 + cw) / a0,
            .b2 = (1.0 + cw) * 0.5 / a0,
            .a1 = -2.0 * cw / a0,
            .a2 = (1.0 - alpha) / a0,
        };
    }

    fn process(self: *Biquad, x: f32) f32 {
        const y = self.b0 * x + self.z1;
        self.z1 = self.b1 * x - self.a1 * y + self.z2;
        self.z2 = self.b2 * x - self.a2 * y;
        return y;
    }
};

inline fn fbits(value: f32) u32 {
    return @bitCast(value);
}

inline fn toFloat(bits: u32) f32 {
    return @bitCast(bits);
}

fn clampf(value: f32, lo: f32, hi: f32) f32 {
    if (!(value > lo)) return lo;
    if (value > hi) return hi;
    return value;
}

/// Rotacion 9D: el frente gira en azimut a `speed_hz` vueltas por segundo.
///
/// Por muestra:
///  1. avanza la fase y calcula `pan = sin(fase) * depth`, entre -1 y 1;
///  2. el frente (mono) pasa por una linea de retardo de la que se leen dos
///     puntos simetricos: el oido lejano recibe la señal hasta 0.75 ms despues;
///  3. se aplica ILD con ganancias de potencia constante (centro = sin cambio);
///  4. el oido que se aleja se filtra con un pasa-bajos (sombra de la cabeza);
///  5. el lateral vuelve sin retardo, algo mas estrecho al girar.
pub const Spatial9D = struct {
    enabled: std.atomic.Value(bool) = .init(false),
    speed_bits: std.atomic.Value(u32) = .init(fbits(0.15)),
    depth_bits: std.atomic.Value(u32) = .init(fbits(0.65)),

    /// Linea de retardo del frente; 2 muestras de margen sobre el ITD maximo.
    delay: [ITD_MAX_FRAMES + 2]f32 = @splat(0),
    pos: usize = 0,
    phase: f32 = 0,
    shadow_l: f32 = 0,
    shadow_r: f32 = 0,

    pub fn set(self: *Spatial9D, on: bool, speed_hz: f32, depth_amount: f32) void {
        self.enabled.store(on, .monotonic);
        self.speed_bits.store(fbits(clampf(speed_hz, MIN_SPEED_HZ, MAX_SPEED_HZ)), .monotonic);
        self.depth_bits.store(fbits(clampf(depth_amount, 0, 1)), .monotonic);
    }

    pub fn isEnabled(self: *const Spatial9D) bool {
        return self.enabled.load(.monotonic);
    }

    pub fn speed(self: *const Spatial9D) f32 {
        return toFloat(self.speed_bits.load(.monotonic));
    }

    pub fn depth(self: *const Spatial9D) f32 {
        return toFloat(self.depth_bits.load(.monotonic));
    }

    /// Vuelve al centro y olvida el estado (al apagar, al cambiar de pista).
    pub fn reset(self: *Spatial9D) void {
        @memset(&self.delay, 0);
        self.pos = 0;
        self.phase = 0;
        self.shadow_l = 0;
        self.shadow_r = 0;
    }

    fn read(self: *const Spatial9D, back: isize) f32 {
        const len: isize = @intCast(self.delay.len);
        const idx = @mod(@as(isize, @intCast(self.pos)) - back, len);
        return self.delay[@intCast(idx)];
    }

    pub fn process(self: *Spatial9D, in_l: f32, in_r: f32) [2]f32 {
        if (!self.enabled.load(.monotonic)) return .{ in_l, in_r };
        const amount = clampf(self.depth(), 0, 1);
        if (amount <= 0) return .{ in_l, in_r };
        const revolutions = clampf(self.speed(), MIN_SPEED_HZ, MAX_SPEED_HZ);

        self.phase += revolutions / SAMPLE_RATE;
        if (self.phase >= 1.0) self.phase -= @floor(self.phase);
        const pan = @sin(self.phase * 2.0 * std.math.pi) * amount;

        const mid = (in_l + in_r) * 0.5;
        const side = (in_l - in_r) * 0.5;

        // ITD: se escribe el frente y se leen dos puntos alrededor del centro.
        self.pos = (self.pos + 1) % self.delay.len;
        self.delay[self.pos] = mid;
        const centre: f32 = @floatFromInt(ITD_MAX_FRAMES / 2);
        const shift: isize = @intFromFloat(@round(pan * centre));
        const mid_l = self.read(@as(isize, @intCast(ITD_MAX_FRAMES / 2)) + shift);
        const mid_r = self.read(@as(isize, @intCast(ITD_MAX_FRAMES / 2)) - shift);

        // ILD de potencia constante: en el centro gl = gr = 1 (sin caida).
        const gl = @sqrt(@max(1.0 - pan, 0.0));
        const gr = @sqrt(@max(1.0 + pan, 0.0));

        // Sombra craneal solo en el oido que se aleja (alpha 1 = sin filtrar).
        const shadow_alpha = onePole(SHADOW_HZ);
        const a_l = 1.0 + (shadow_alpha - 1.0) * clampf(pan, 0, 1);
        const a_r = 1.0 + (shadow_alpha - 1.0) * clampf(-pan, 0, 1);
        self.shadow_l += (mid_l - self.shadow_l) * a_l;
        self.shadow_r += (mid_r - self.shadow_r) * a_r;

        // Al girar, el lateral se estrecha un poco para no sonar roto.
        const side_gain = 1.0 - 0.25 * amount;
        return .{
            self.shadow_l * gl + side * side_gain,
            self.shadow_r * gr - side * side_gain,
        };
    }
};

/// Potenciador estereo: ancho Mid/Side y realce armonico de graves.
///
/// El ancho reutiliza el mando historico `ch_engine_set_stereo_width`
/// (0 = mono, 1 = natural, 2 = ultra ancho). El `punch` aisla la banda grave,
/// la satura con `tanh` y devuelve solo los armonicos que aparecen: sube la
/// pegada sin inflar el nivel ni comerse el limitador.
pub const StereoEnhancer = struct {
    width_bits: std.atomic.Value(u32) = .init(fbits(1.0)),
    punch_bits: std.atomic.Value(u32) = .init(fbits(0.0)),

    bass_lp: f32 = 0,
    bass_hp: f32 = 0,

    pub fn set(self: *StereoEnhancer, new_width: f32, new_punch: f32) void {
        self.width_bits.store(fbits(clampf(new_width, 0, 2)), .monotonic);
        self.punch_bits.store(fbits(clampf(new_punch, 0, 1)), .monotonic);
    }

    pub fn setWidth(self: *StereoEnhancer, new_width: f32) void {
        self.width_bits.store(fbits(clampf(new_width, 0, 2)), .monotonic);
    }

    pub fn width(self: *const StereoEnhancer) f32 {
        return toFloat(self.width_bits.load(.monotonic));
    }

    pub fn punch(self: *const StereoEnhancer) f32 {
        return toFloat(self.punch_bits.load(.monotonic));
    }

    /// Armonicos del grave aislado (sin DC) que se suman al centro.
    fn punchExtra(self: *StereoEnhancer, mid: f32, drive_amount: f32) f32 {
        self.bass_lp += (mid - self.bass_lp) * onePole(BASS_HZ);
        self.bass_hp += (self.bass_lp - self.bass_hp) * onePole(BASS_HP_HZ);
        const bass = self.bass_lp - self.bass_hp;
        if (bass == 0) return 0;
        // tanh comprime y genera armonicos impares; el residuo es lo que se oye.
        const driven = bass * (1.0 + 4.0 * drive_amount);
        const harmonic = std.math.tanh(driven) - bass;
        return harmonic * 0.35 * drive_amount;
    }

    pub fn process(self: *StereoEnhancer, in_l: f32, in_r: f32) [2]f32 {
        const w = clampf(self.width(), 0, 2);
        const pk = clampf(self.punch(), 0, 1);
        if (w == 1.0 and pk <= 0) return .{ in_l, in_r };

        var mid = (in_l + in_r) * 0.5;
        const side = (in_l - in_r) * 0.5 * w;
        if (pk > 0) mid += self.punchExtra(mid, pk);
        return .{ mid + side, mid - side };
    }
};

/// Modo karaoke: quita el centro (voz) sin vaciar el ritmo.
///
/// El centro se separa en tres zonas: por debajo de ~130 Hz (bombo y bajo) y
/// por encima de ~7 kHz (platillos y aire) se conservan, y solo la banda de la
/// voz se atenúa según `amount`. Antes se quitaba todo el centro por encima de
/// 130 Hz, que en un altavoz de móvil se lleva también el golpe del ritmo.
pub const VocalCut = struct {
    amount_bits: std.atomic.Value(u32) = .init(fbits(0.0)),

    /// Banda de la voz: 130 Hz – 7 kHz. Se resta del centro; lo que queda
    /// (bombo, bajo y aire) suena intacto. Dos secciones por lado (4º orden)
    /// para que el corte sea limpio y no se lleve la música de los extremos.
    band_low: Biquad = .{},
    band_low2: Biquad = .{},
    band_high: Biquad = .{},
    band_high2: Biquad = .{},
    ready: bool = false,

    fn ensureFilters(self: *VocalCut) void {
        if (self.ready) return;
        self.band_low = Biquad.lowPass(VOCAL_AIR_HZ, SAMPLE_RATE);
        self.band_low2 = Biquad.lowPass(VOCAL_AIR_HZ, SAMPLE_RATE);
        self.band_high = Biquad.highPass(VOCAL_CUT_HZ, SAMPLE_RATE);
        self.band_high2 = Biquad.highPass(VOCAL_CUT_HZ, SAMPLE_RATE);
        self.ready = true;
    }

    pub fn set(self: *VocalCut, new_amount: f32) void {
        self.amount_bits.store(fbits(clampf(new_amount, 0, 1)), .monotonic);
    }

    pub fn amount(self: *const VocalCut) f32 {
        return toFloat(self.amount_bits.load(.monotonic));
    }

    pub fn process(self: *VocalCut, in_l: f32, in_r: f32) [2]f32 {
        const level = clampf(self.amount(), 0, 1);
        if (level <= 0) return .{ in_l, in_r };

        self.ensureFilters();

        const mid = (in_l + in_r) * 0.5;
        const side = (in_l - in_r) * 0.5;

        // Pasa-banda de la voz en cascada (4º orden): los bordes caen el doble
        // de rápido, así que se quita la voz sin comerse graves ni aire.
        const voice = self.band_high2.process(
            self.band_high.process(
                self.band_low2.process(self.band_low.process(mid)),
            ),
        );
        // Curva perceptual: en el 85 % que fija el interruptor ya se cancela
        // casi por completo (≈97 %), en vez de dejar un 15 % de voz colándose.
        const depth = 1.0 - (1.0 - level) * (1.0 - level);
        const centre = mid - depth * voice;
        // Compensación: al quitar la banda central la pista pierde cuerpo; se
        // devuelve parte de esa energía para que no parezca que solo baja el
        // volumen. El limitador protege de cualquier exceso.
        const out_centre = centre * (1.0 + (VOCAL_MAKEUP - 1.0) * level);
        return .{ out_centre + side, out_centre - side };
    }
};

/// Coro: copias de la señal desafinadas y con retardos distintos, como si
/// cantaran varias personas a la vez. 0 = apagado; 1..4 voces extra.
///
/// Cada voz lee la línea de retardo con un LFO propio (fase, velocidad y
/// retardo base distintos), así no se pegan entre sí, y se panea alternando
/// izquierda/derecha. Realtime: sin reservar memoria ni bloquear.
pub const Chorus = struct {
    voices_bits: std.atomic.Value(u32) = .init(0),

    buf_l: [CHORUS_BUFFER]f32 = @splat(0),
    buf_r: [CHORUS_BUFFER]f32 = @splat(0),
    pos: usize = 0,
    phase: [CHORUS_MAX_VOICES]f32 = .{ 0, 0, 0, 0 },

    /// Velocidad (Hz) y retardo base (ms) por voz, fijos y distintos entre sí.
    const RATE: [CHORUS_MAX_VOICES]f32 = .{ 0.60, 0.75, 0.90, 1.10 };
    const BASE_MS: [CHORUS_MAX_VOICES]f32 = .{ 12.0, 17.0, 23.0, 30.0 };
    const DEPTH_MS: f32 = 4.0;

    pub fn set(self: *Chorus, count: u32) void {
        const max: u32 = @intCast(CHORUS_MAX_VOICES);
        self.voices_bits.store(@min(count, max), .monotonic);
    }

    pub fn voices(self: *const Chorus) u32 {
        return self.voices_bits.load(.monotonic);
    }

    pub fn isEnabled(self: *const Chorus) bool {
        return self.voices() > 0;
    }

    pub fn process(self: *Chorus, in_l: f32, in_r: f32) [2]f32 {
        const count: usize = @intCast(self.voices());
        if (count == 0) return .{ in_l, in_r };

        self.buf_l[self.pos] = in_l;
        self.buf_r[self.pos] = in_r;

        // Potencia constante: dry^2 + count*wet^2 ≈ 1, así encender el coro no
        // baja el volumen (el fallo anterior: dry 0.55 dejaba la pista floja y
        // en el altavoz mono los retardos se cancelaban). El wet por voz cae
        // con la raíz del número para que 4 voces sumen más que 1.
        const dry: f32 = 0.72;
        var out_l = in_l * dry;
        var out_r = in_r * dry;
        const wet = 0.70 / std.math.sqrt(@as(f32, @floatFromInt(count)));
        var i: usize = 0;
        while (i < count) : (i += 1) {
            self.phase[i] += RATE[i] * 2.0 * std.math.pi / SAMPLE_RATE;
            if (self.phase[i] > 2.0 * std.math.pi) self.phase[i] -= 2.0 * std.math.pi;
            const mod = std.math.sin(self.phase[i]);
            const delay = (BASE_MS[i] + DEPTH_MS * mod) * 0.001 * SAMPLE_RATE;
            const d: usize = @intFromFloat(@max(delay, 1.0));
            const idx = if (d <= self.pos) self.pos - d else self.pos + CHORUS_BUFFER - d;
            const vl = self.buf_l[idx];
            const vr = self.buf_r[idx];
            // Paneo de potencia constante (cos/sin): no infla ni adelgaza.
            const pan: f32 = if (i % 2 == 0) -0.45 else 0.45;
            const angle = (pan + 1.0) * std.math.pi * 0.25;
            const gl = @cos(angle);
            const gr = @sin(angle);
            out_l += vl * wet * gl;
            out_r += vr * wet * gr;
        }
        self.pos = if (self.pos + 1 >= CHORUS_BUFFER) 0 else self.pos + 1;
        return .{ out_l, out_r };
    }
};

/// Crossfeed Bauer para auriculares (#28).
///
/// Mezcla en cada oído una parte del opuesto **filtrada y retardada**: el
/// pasa-bajos de 700 Hz imita la sombra de la cabeza (los agudos no cruzan) y
/// el retardo de 12 muestras (250 µs) evita que las dos señales se sumen en
/// fase justo en el centro, que es lo que hace que el sonido "se pegue" a la
/// cabeza. Con auriculares reduce la fatiga; con altavoces no se usa.
pub const Crossfeed = struct {
    enabled: std.atomic.Value(bool) = .init(false),
    level_bits: std.atomic.Value(u32) = .init(fbits(0.5)),

    lp_l: f32 = 0,
    lp_r: f32 = 0,
    delay_l: [CROSSFEED_DELAY_FRAMES]f32 = @splat(0),
    delay_r: [CROSSFEED_DELAY_FRAMES]f32 = @splat(0),
    pos: usize = 0,

    pub fn set(self: *Crossfeed, on: bool, new_level: f32) void {
        self.enabled.store(on, .monotonic);
        self.level_bits.store(fbits(clampf(new_level, 0, 1)), .monotonic);
        if (!on) self.reset();
    }

    pub fn isEnabled(self: *const Crossfeed) bool {
        return self.enabled.load(.monotonic);
    }

    pub fn level(self: *const Crossfeed) f32 {
        return toFloat(self.level_bits.load(.monotonic));
    }

    pub fn reset(self: *Crossfeed) void {
        self.lp_l = 0;
        self.lp_r = 0;
        @memset(&self.delay_l, 0);
        @memset(&self.delay_r, 0);
        self.pos = 0;
    }

    pub fn process(self: *Crossfeed, in_l: f32, in_r: f32) [2]f32 {
        if (!self.enabled.load(.monotonic)) return .{ in_l, in_r };
        const amount = clampf(self.level(), 0, 1);
        if (amount <= 0) return .{ in_l, in_r };
        const wet = 0.6 * amount;

        // Retardo exacto de CROSSFEED_DELAY_FRAMES muestras: se lee antes de
        // escribir en la misma posición (el hueco es de una vuelta completa).
        self.pos = (self.pos + 1) % CROSSFEED_DELAY_FRAMES;
        const fed_l = self.delay_l[self.pos];
        const fed_r = self.delay_r[self.pos];
        self.delay_l[self.pos] = in_l;
        self.delay_r[self.pos] = in_r;

        // Lo que entra al oído izquierdo viene del derecho, y al revés.
        const alpha = onePole(CROSSFEED_HZ);
        self.lp_l += (fed_r - self.lp_l) * alpha;
        self.lp_r += (fed_l - self.lp_r) * alpha;

        const dry = 1.0 - wet * 0.5;
        return .{ in_l * dry + self.lp_l * wet, in_r * dry + self.lp_r * wet };
    }
};

/// Compresor de modo noche (#38).
///
/// Un seguidor de envolvente RMS (ataque 2 ms, relajación 300 ms) mide el nivel
/// de los dos canales juntos; por encima de -12 dBFS la señal se comprime con
/// relación hasta 4:1 y una ganancia de compensación devuelve el nivel medio.
/// Asi los pasajes flojos suben y los picos no despiertan a nadie. Va antes del
/// limitador, que sigue siendo la última red.
pub const NightMode = struct {
    enabled: std.atomic.Value(bool) = .init(false),
    amount_bits: std.atomic.Value(u32) = .init(fbits(0.5)),

    env: f32 = 0,
    gain: f32 = 1,

    pub fn set(self: *NightMode, on: bool, new_amount: f32) void {
        self.enabled.store(on, .monotonic);
        self.amount_bits.store(fbits(clampf(new_amount, 0, 1)), .monotonic);
        if (!on) self.reset();
    }

    pub fn isEnabled(self: *const NightMode) bool {
        return self.enabled.load(.monotonic);
    }

    pub fn amount(self: *const NightMode) f32 {
        return toFloat(self.amount_bits.load(.monotonic));
    }

    pub fn reset(self: *NightMode) void {
        self.env = 0;
        self.gain = 1;
    }

    pub fn process(self: *NightMode, in_l: f32, in_r: f32) [2]f32 {
        if (!self.enabled.load(.monotonic)) return .{ in_l, in_r };
        const level_amount = clampf(self.amount(), 0, 1);
        if (level_amount <= 0) return .{ in_l, in_r };

        const power = (in_l * in_l + in_r * in_r) * 0.5;
        const attack = onePole(1.0 / NIGHT_ATTACK_S / (2.0 * std.math.pi));
        const release = onePole(1.0 / NIGHT_RELEASE_S / (2.0 * std.math.pi));
        const coeff = if (power > self.env) attack else release;
        self.env += (power - self.env) * coeff;

        const level = @sqrt(@max(self.env, 0));
        const ratio = 1.0 + 3.0 * level_amount; // 1:1 .. 4:1
        var desired: f32 = 1;
        if (level > NIGHT_THRESHOLD) {
            const over = level / NIGHT_THRESHOLD;
            desired = std.math.pow(f32, over, 1.0 / ratio - 1.0);
        }
        // Compensacion: devuelve lo que quita el compresor para que el volumen
        // medio no caiga (hasta +3.5 dB con amount = 1).
        const makeup = 1.0 + 0.4 * level_amount;
        const target = desired * makeup;

        // Suavizado de la ganancia: sin escalones audibles entre muestras.
        const smooth = onePole(200.0);
        self.gain += (target - self.gain) * smooth;
        return .{ in_l * self.gain, in_r * self.gain };
    }
};

/// Cadena completa en el orden en que suena.
pub const Dsp = struct {
    vocal: VocalCut = .{},
    chorus: Chorus = .{},
    spatial: Spatial9D = .{},
    enhancer: StereoEnhancer = .{},
    crossfeed: Crossfeed = .{},
    night: NightMode = .{},

    /// Ajustes de la cadena sin su estado (retardos, sombras, filtros). Sirve
    /// para clonar la configuracion de un motor en otro sitio, por ejemplo el
    /// exportador WAV, sin arrastrar el historial del hilo de audio.
    pub const Settings = struct {
        width: f32 = 1,
        punch: f32 = 0,
        vocal: f32 = 0,
        chorus: u32 = 0,
        spatial_on: bool = false,
        spatial_speed: f32 = 0.15,
        spatial_depth: f32 = 0.65,
        crossfeed_on: bool = false,
        crossfeed: f32 = 0,
        night_on: bool = false,
        night: f32 = 0,
    };

    pub fn settings(self: *const Dsp) Settings {
        return .{
            .width = self.enhancer.width(),
            .punch = self.enhancer.punch(),
            .vocal = self.vocal.amount(),
            .chorus = self.chorus.voices(),
            .spatial_on = self.spatial.isEnabled(),
            .spatial_speed = self.spatial.speed(),
            .spatial_depth = self.spatial.depth(),
            .crossfeed_on = self.crossfeed.isEnabled(),
            .crossfeed = self.crossfeed.level(),
            .night_on = self.night.isEnabled(),
            .night = self.night.amount(),
        };
    }

    pub fn applySettings(self: *Dsp, s: Settings) void {
        self.enhancer.set(s.width, s.punch);
        self.vocal.set(s.vocal);
        self.chorus.set(s.chorus);
        self.spatial.set(s.spatial_on, s.spatial_speed, s.spatial_depth);
        self.crossfeed.set(s.crossfeed_on, s.crossfeed);
        self.night.set(s.night_on, s.night);
    }

    pub fn process(self: *Dsp, in_l: f32, in_r: f32) [2]f32 {
        const cut = self.vocal.process(in_l, in_r);
        const sing = self.chorus.process(cut[0], cut[1]);
        const space = self.spatial.process(sing[0], sing[1]);
        const wide = self.enhancer.process(space[0], space[1]);
        const fed = self.crossfeed.process(wide[0], wide[1]);
        return self.night.process(fed[0], fed[1]);
    }

    /// ¿Hay algo encendido? Evita recorrer la cadena cuando no hace falta.
    pub fn isIdle(self: *const Dsp) bool {
        return !self.spatial.isEnabled() and
            !self.crossfeed.isEnabled() and
            !self.night.isEnabled() and
            self.vocal.amount() <= 0 and
            self.chorus.voices() == 0 and
            self.enhancer.punch() <= 0 and
            self.enhancer.width() == 1.0;
    }
};

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

/// Amplitud estimada de una sinusoide por proyeccion en cuadratura.
fn amplitude(samples: []const f32, freq: f32) f64 {
    const w = 2.0 * std.math.pi * freq / SAMPLE_RATE;
    var re: f64 = 0;
    var im: f64 = 0;
    for (samples, 0..) |x, i| {
        const phase = w * @as(f64, @floatFromInt(i));
        re += @as(f64, x) * @cos(phase);
        im += @as(f64, x) * @sin(phase);
    }
    const n: f64 = @floatFromInt(@max(samples.len, 1));
    return @sqrt(re * re + im * im) * 2.0 / n;
}

fn sineInto(buffer: []f32, freq: f32, gain: f32) void {
    for (buffer, 0..) |*slot, i| {
        const t = @as(f32, @floatFromInt(i)) / SAMPLE_RATE;
        slot.* += gain * @sin(2.0 * std.math.pi * freq * t);
    }
}

test "9d: apagado es identidad exacta" {
    var spatial: Spatial9D = .{};
    const out = spatial.process(0.3, -0.2);
    try std.testing.expectEqual(@as(f32, 0.3), out[0]);
    try std.testing.expectEqual(@as(f32, -0.2), out[1]);
}

test "9d: profundidad cero no toca la señal" {
    var spatial: Spatial9D = .{};
    spatial.set(true, 0.5, 0);
    var i: usize = 0;
    while (i < 512) : (i += 1) {
        const x = @sin(2.0 * std.math.pi * 220.0 * @as(f32, @floatFromInt(i)) / SAMPLE_RATE);
        const out = spatial.process(x, x);
        try std.testing.expectApproxEqAbs(x, out[0], 1e-6);
        try std.testing.expectApproxEqAbs(x, out[1], 1e-6);
    }
}

test "9d: la rotacion separa los canales (ITD + ILD + sombra)" {
    var spatial: Spatial9D = .{};
    spatial.set(true, 1.0, 1.0);

    var diff_sum: f64 = 0;
    var right_louder: usize = 0;
    const frames = 48000; // una vuelta completa a 1 Hz
    var i: usize = 0;
    while (i < frames) : (i += 1) {
        const x = 0.5 * @sin(2.0 * std.math.pi * 440.0 * @as(f32, @floatFromInt(i)) / SAMPLE_RATE);
        const out = spatial.process(x, x); // señal mono: todo el efecto es del motor
        diff_sum += @abs(out[0] - out[1]);
        if (out[1] > out[0] + 0.01) right_louder += 1;
    }
    const mean_diff = diff_sum / @as(f64, frames);
    // Sin 9D, un tono mono da canales identicos (diferencia 0).
    try std.testing.expect(mean_diff > 0.02);
    // La imagen gira: hay tramos en los que manda la derecha y tramos la izquierda.
    try std.testing.expect(right_louder > 1000);
}

test "9d: la fase no se escapa y el retardo no pasa de 0.75 ms" {
    var spatial: Spatial9D = .{};
    spatial.set(true, 2.0, 1.0);
    var i: usize = 0;
    while (i < 200000) : (i += 1) {
        _ = spatial.process(0.1, 0.1);
    }
    try std.testing.expect(spatial.phase >= 0 and spatial.phase < 1.0);
    // 36 frames a 48 kHz son 0.75 ms exactos (el maximo del contrato).
    try std.testing.expect(@as(f32, @floatFromInt(ITD_MAX_FRAMES)) / SAMPLE_RATE <= 0.00075);
}

test "9d: parametros fuera de rango se recortan" {
    var spatial: Spatial9D = .{};
    spatial.set(true, 99, 3);
    try std.testing.expectEqual(@as(f32, MAX_SPEED_HZ), spatial.speed());
    try std.testing.expectEqual(@as(f32, 1.0), spatial.depth());
    spatial.set(true, -1, -1);
    try std.testing.expectEqual(@as(f32, MIN_SPEED_HZ), spatial.speed());
    try std.testing.expectEqual(@as(f32, 0.0), spatial.depth());
}

test "9d: velocidad 0 fija el frente sin girar" {
    var spatial: Spatial9D = .{};
    spatial.set(true, 0, 0.8);
    try std.testing.expectEqual(@as(f32, 0.0), spatial.speed());

    var i: usize = 0;
    while (i < 4800) : (i += 1) {
        const out = spatial.process(0.2, 0.2);
        try std.testing.expect(std.math.isFinite(out[0]) and std.math.isFinite(out[1]));
    }
    // Sin velocidad la fase no avanza: el frente se queda en el mismo punto.
    try std.testing.expectEqual(@as(f32, 0.0), spatial.phase);
}

test "estereo: ancho 0 colapsa a mono y ancho 2 duplica el lateral" {
    var enhancer: StereoEnhancer = .{};
    enhancer.set(0, 0);
    const mono = enhancer.process(0.8, 0.2);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), mono[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5), mono[1], 1e-6);

    enhancer.set(2, 0);
    const wide = enhancer.process(0.8, 0.2);
    try std.testing.expectApproxEqAbs(@as(f32, 1.1), wide[0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, -0.1), wide[1], 1e-6);
}

test "estereo: ancho 1 sin punch es identidad" {
    var enhancer: StereoEnhancer = .{};
    enhancer.set(1, 0);
    const out = enhancer.process(0.3, -0.7);
    try std.testing.expectEqual(@as(f32, 0.3), out[0]);
    try std.testing.expectEqual(@as(f32, -0.7), out[1]);
}

test "estereo: el punch de graves genera armonicos sin perder el fundamental" {
    var enhancer: StereoEnhancer = .{};
    enhancer.set(1, 0);

    const frames = 4800;
    var clean: [frames]f32 = @splat(0);
    var punched: [frames]f32 = @splat(0);
    sineInto(&clean, 60, 0.45);

    // Se procesa la señal por la cadena, muestra a muestra.
    enhancer.set(1, 1);
    var i: usize = 0;
    while (i < frames) : (i += 1) {
        const out = enhancer.process(clean[i], clean[i]);
        punched[i] = out[0];
    }

    const fundamental = amplitude(&punched, 60);
    const harmonic = amplitude(&punched, 180);
    // El fundamental sigue ahi (no es un filtro) y aparece un 3er armonico.
    try std.testing.expect(fundamental > 0.30);
    try std.testing.expect(harmonic > 0.01);
    try std.testing.expect(harmonic < fundamental);
}

test "karaoke: corta el centro agudo y conserva los subgraves" {
    var vocal: VocalCut = .{};
    vocal.set(1);

    const frames = 9600;
    var source: [frames]f32 = @splat(0);
    sineInto(&source, 60, 0.4); // bombo/bajo por el centro
    sineInto(&source, 1000, 0.4); // voz por el centro
    var out: [frames]f32 = @splat(0);

    var i: usize = 0;
    while (i < frames) : (i += 1) {
        const r = vocal.process(source[i], source[i]);
        out[i] = r[0];
    }

    const bass = amplitude(&out, 60);
    const voice = amplitude(&out, 1000);
    // El grave se queda practicamente igual...
    try std.testing.expect(bass > 0.4 * 0.85);
    // ...y la voz desaparece.
    try std.testing.expect(voice < 0.4 * 0.12);
    try std.testing.expect(voice < bass * 0.3);
}

test "karaoke: al 85 % ya quita casi toda la voz y respeta el lateral" {
    const frames = 9600;
    var centre: [frames]f32 = @splat(0);
    var side: [frames]f32 = @splat(0);
    sineInto(&centre, 1000, 0.4); // voz centrada
    sineInto(&side, 1000, 0.4); // instrumento lateral (L-R)

    // Dos instancias: una procesa la voz centrada y otra el lateral, como dos
    // pistas reales (cada `VocalCut` arrastra su propio estado de filtros).
    var vocal_c: VocalCut = .{};
    vocal_c.set(0.85);
    var vocal_s: VocalCut = .{};
    vocal_s.set(0.85);

    var out_c: [frames]f32 = @splat(0);
    var out_s: [frames]f32 = @splat(0);
    var i: usize = 0;
    while (i < frames) : (i += 1) {
        out_c[i] = vocal_c.process(centre[i], centre[i])[0];
        const s = vocal_s.process(side[i], -side[i]);
        out_s[i] = (s[0] - s[1]) * 0.5;
    }

    // La voz centrada casi desaparece ya en el 85 %...
    const voice_left = amplitude(&out_c, 1000);
    try std.testing.expect(voice_left < 0.4 * 0.08);
    // ...y el contenido lateral (lo que va en L-R) se conserva.
    const side_left = amplitude(&out_s, 1000);
    try std.testing.expect(side_left > 0.4 * 0.9);
}

test "karaoke: sin amount no filtra nada" {
    var vocal: VocalCut = .{};
    const out = vocal.process(0.25, -0.5);
    try std.testing.expectEqual(@as(f32, 0.25), out[0]);
    try std.testing.expectEqual(@as(f32, -0.5), out[1]);
}

test "coro: apagado es identidad y encendido no se dispara" {
    var chorus: Chorus = .{};
    const off = chorus.process(0.3, -0.2);
    try std.testing.expectEqual(@as(f32, 0.3), off[0]);
    try std.testing.expectEqual(@as(f32, -0.2), off[1]);

    chorus.set(3);
    try std.testing.expect(chorus.isEnabled());
    var peak: f32 = 0;
    var i: usize = 0;
    while (i < 9600) : (i += 1) {
        const out = chorus.process(0.3, -0.2);
        peak = @max(peak, @max(@abs(out[0]), @abs(out[1])));
    }
    try std.testing.expect(peak < 1.0);
    try std.testing.expect(peak > 0.0);

    chorus.set(0);
    try std.testing.expect(!chorus.isEnabled());
}

test "coro: cambia la señal de verdad (no es identidad)" {
    var chorus: Chorus = .{};
    chorus.set(2);

    const frames = 9600;
    var src: [frames]f32 = @splat(0);
    sineInto(&src, 440, 0.3);
    var diff_energy: f64 = 0;
    var src_energy: f64 = 0;
    var out_peak: f32 = 0;

    var i: usize = 0;
    while (i < frames) : (i += 1) {
        const out = chorus.process(src[i], src[i]);
        const d = out[0] - src[i];
        diff_energy += @as(f64, d) * d;
        src_energy += @as(f64, src[i]) * src[i];
        out_peak = @max(out_peak, @abs(out[0]));
    }

    // La salida se separa de la entrada (el coro hace algo real), pero no se
    // dispara: el pico sigue por debajo del techo del limitador.
    try std.testing.expect(diff_energy > src_energy * 0.05);
    try std.testing.expect(out_peak < 1.0);
    try std.testing.expect(out_peak > 0.15);
}

test "coro: no baja el volumen (potencia parecida a la entrada)" {
    var chorus: Chorus = .{};
    chorus.set(3);

    const frames = 48000; // 1 s: cubre varios ciclos del LFO
    var src: [frames]f32 = @splat(0);
    sineInto(&src, 440, 0.3);

    var in_energy: f64 = 0;
    var out_energy: f64 = 0;
    var i: usize = 0;
    while (i < frames) : (i += 1) {
        const out = chorus.process(src[i], src[i]);
        in_energy += 2.0 * @as(f64, src[i]) * src[i];
        out_energy += @as(f64, out[0]) * out[0] + @as(f64, out[1]) * out[1];
    }

    // La energía de salida debe quedar cerca de la de entrada: encender el coro
    // no puede percibirse como «bajar el volumen».
    const ratio = out_energy / in_energy;
    try std.testing.expect(ratio > 0.7);
    try std.testing.expect(ratio < 1.5);
}

test "cadena: con todo apagado es la identidad" {
    var dsp: Dsp = .{};
    try std.testing.expect(dsp.isIdle());
    const out = dsp.process(0.11, -0.42);
    try std.testing.expectEqual(@as(f32, 0.11), out[0]);
    try std.testing.expectEqual(@as(f32, -0.42), out[1]);
}

test "crossfeed: apagado es identidad y encendido mezcla el canal opuesto" {
    var cf: Crossfeed = .{};
    const off = cf.process(0.6, 0.0);
    try std.testing.expectEqual(@as(f32, 0.6), off[0]);

    cf.set(true, 1.0);
    var out: [2]f32 = .{ 0, 0 };
    var i: usize = 0;
    while (i < 2000) : (i += 1) {
        // Solo derecha: tras el retardo, algo tiene que llegar a la izquierda.
        out = cf.process(0.0, 0.8);
    }
    try std.testing.expect(out[0] > 0.1); // cruzado, filtrado y atenuado
    try std.testing.expect(out[0] < 0.8); // nunca tanto como el original
    // Con la entrada en silencio total, la salida se va a cero.
    i = 0;
    while (i < 4000) : (i += 1) out = cf.process(0.0, 0.0);
    try std.testing.expect(@abs(out[0]) < 1e-3);
}

test "crossfeed: los agudos no cruzan (el paso bajo de 700 Hz los quita)" {
    var cf: Crossfeed = .{};
    cf.set(true, 1.0);
    // Tono agudo solo por la derecha: lo cruzado tiene que ser mucho menor.
    var sum_l: f64 = 0;
    var sum_r: f64 = 0;
    var i: usize = 0;
    while (i < 4800) : (i += 1) {
        const x = 0.5 * @sin(2.0 * std.math.pi * 8000.0 * @as(f32, @floatFromInt(i)) / SAMPLE_RATE);
        const out = cf.process(0, x);
        sum_l += @abs(out[0]);
        sum_r += @abs(out[1]);
    }
    try std.testing.expect(sum_l < sum_r * 0.35);
}

test "modo noche: los pasajes flojos suben y los fuertes bajan" {
    var night: NightMode = .{};
    night.set(true, 1.0);

    // Paso flojo (RMS muy por debajo del umbral): la compensacion lo sube.
    var quiet_in: f64 = 0;
    var quiet_out: f64 = 0;
    var i: usize = 0;
    while (i < 24000) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / SAMPLE_RATE;
        const x = 0.06 * @sin(2.0 * std.math.pi * 220.0 * t);
        const out = night.process(x, x);
        quiet_in += @as(f64, x) * x;
        quiet_out += @as(f64, out[0]) * out[0];
    }
    try std.testing.expect(quiet_out > quiet_in * 1.3);

    // Paso fuerte: la envolvente ya esta arriba y la ganancia comprime.
    var loud_in: f64 = 0;
    var loud_out: f64 = 0;
    i = 0;
    while (i < 24000) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / SAMPLE_RATE;
        const x = 0.9 * @sin(2.0 * std.math.pi * 220.0 * t);
        const out = night.process(x, x);
        // Se mide en la segunda mitad, cuando la envolvente ya se asento.
        if (i > 12000) {
            loud_in += @as(f64, x) * x;
            loud_out += @as(f64, out[0]) * out[0];
        }
    }
    try std.testing.expect(loud_out < loud_in * 0.8);
}

test "modo noche: apagado o con amount 0 es identidad" {
    var night: NightMode = .{};
    const off = night.process(0.7, -0.3);
    try std.testing.expectEqual(@as(f32, 0.7), off[0]);
    try std.testing.expectEqual(@as(f32, -0.3), off[1]);
    night.set(true, 0);
    const zero = night.process(0.7, -0.3);
    try std.testing.expectEqual(@as(f32, 0.7), zero[0]);
    try std.testing.expectEqual(@as(f32, -0.3), zero[1]);
}

test "cadena: crossfeed y modo noche entran en el orden correcto" {
    var dsp_chain: Dsp = .{};
    try std.testing.expect(dsp_chain.isIdle());
    dsp_chain.crossfeed.set(true, 0.8);
    try std.testing.expect(!dsp_chain.isIdle());
    dsp_chain.crossfeed.set(false, 0.8);
    dsp_chain.night.set(true, 0.5);
    try std.testing.expect(!dsp_chain.isIdle());
    dsp_chain.night.set(false, 0.5);
    try std.testing.expect(dsp_chain.isIdle());
}

test "dsp: los ajustes se pueden clonar sin estado" {
    var a: Dsp = .{};
    a.vocal.set(0.5);
    a.spatial.set(true, 0.4, 0.7);
    a.enhancer.set(1.4, 0.3);
    a.crossfeed.set(true, 0.6);
    a.night.set(true, 0.45);

    var b: Dsp = .{};
    b.applySettings(a.settings());
    try std.testing.expectEqual(@as(f32, 0.5), b.vocal.amount());
    try std.testing.expect(b.spatial.isEnabled());
    try std.testing.expectApproxEqAbs(@as(f32, 0.4), b.spatial.speed(), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.7), b.spatial.depth(), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1.4), b.enhancer.width(), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 0.3), b.enhancer.punch(), 1e-6);
    try std.testing.expect(b.crossfeed.isEnabled());
    try std.testing.expectApproxEqAbs(@as(f32, 0.6), b.crossfeed.level(), 1e-6);
    try std.testing.expect(b.night.isEnabled());
    try std.testing.expectApproxEqAbs(@as(f32, 0.45), b.night.amount(), 1e-6);
    // El clon arranca limpio: sin historial, la primera muestra no es basura.
    const out = b.process(0, 0);
    try std.testing.expect(@abs(out[0]) < 1e-3 and @abs(out[1]) < 1e-3);
}
