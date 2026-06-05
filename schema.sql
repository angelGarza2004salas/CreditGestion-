-- =============================================================
--  CRÉDITO ÁMBAR — Schema PostgreSQL  (idempotente)
--  Re-ejecutable sin errores: usa IF NOT EXISTS y bloques DO $$
--  Motor: PostgreSQL 15+
-- =============================================================

-- Extensiones necesarias
CREATE EXTENSION IF NOT EXISTS "pgcrypto";
-- extensión unaccent eliminada (no se usa en índices)

-- =============================================================
--  ENUMS  (bloque DO $$ para tolerancia a duplicados)
-- =============================================================

DO $$ BEGIN
    CREATE TYPE estado_solicitud AS ENUM (
        'pendiente', 'en_revision', 'aprobada',
        'aprobada_monto_menor', 'rechazada'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE estado_credito AS ENUM (
        'activo', 'al_corriente', 'con_atraso',
        'en_castigo', 'liquidado', 'cancelado'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE estado_pago AS ENUM (
        'pendiente', 'pagado', 'pagado_con_multa',
        'fallido', 'condonado'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE tipo_pago AS ENUM (
        'normal',
        'castigo',
        'renovacion'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE estado_garantia AS ENUM (
        'libre', 'en_credito', 'entregada', 'liberada'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE tipo_garantia AS ENUM (
        'electrodomestico', 'joya', 'vehiculo',
        'electronico', 'otro'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE metodo_pago AS ENUM (
        'efectivo', 'transferencia', 'deposito'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TYPE tipo_vivienda AS ENUM (
        'propia', 'rentada', 'familiar', 'otro'
    );
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  FUNCIÓN UTILITARIA: updated_at automático
--  CREATE OR REPLACE ya es idempotente por sí solo
-- =============================================================

CREATE OR REPLACE FUNCTION fn_set_updated_at()
RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

-- =============================================================
--  1. EMPLEADO
-- =============================================================

CREATE TABLE IF NOT EXISTS empleado (
    id               UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    nombre           VARCHAR(80)  NOT NULL,
    apellido_paterno VARCHAR(60)  NOT NULL,
    apellido_materno VARCHAR(60),
    email            VARCHAR(150) NOT NULL UNIQUE,
    password_hash    TEXT         NOT NULL,
    telefono         VARCHAR(15),
    cargo            VARCHAR(80)  NOT NULL DEFAULT 'Agente',
    foto_url         TEXT,
    activo           BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at       TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_empleado_email ON empleado (email);

DO $$ BEGIN
    CREATE TRIGGER trg_empleado_updated_at
        BEFORE UPDATE ON empleado
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  2. CLIENTE
-- =============================================================

CREATE TABLE IF NOT EXISTS cliente (
    id                   UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    empleado_registro_id UUID         NOT NULL REFERENCES empleado(id),
    nombre               VARCHAR(80)  NOT NULL,
    apellido_paterno     VARCHAR(60)  NOT NULL,
    apellido_materno     VARCHAR(60),
    curp                 CHAR(18)     UNIQUE,
    rfc                  VARCHAR(13)  UNIQUE,
    fecha_nacimiento     DATE,
    telefono_celular     VARCHAR(15)  NOT NULL,
    telefono_adicional   VARCHAR(15),
    email                VARCHAR(150),
    foto_url             TEXT,
    activo               BOOLEAN      NOT NULL DEFAULT TRUE,
    es_cliente_cumplido  BOOLEAN      NOT NULL DEFAULT FALSE,
    total_creditos       SMALLINT     NOT NULL DEFAULT 0,
    created_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
    updated_at           TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_cliente_empleado ON cliente (empleado_registro_id);
CREATE INDEX IF NOT EXISTS ix_cliente_curp     ON cliente (curp) WHERE curp IS NOT NULL;

-- Índices simples para búsqueda por nombre (confiables, sin dependencias)
CREATE INDEX IF NOT EXISTS ix_cliente_nombre           ON cliente (nombre);
CREATE INDEX IF NOT EXISTS ix_cliente_apellido_paterno ON cliente (apellido_paterno);

DO $$ BEGIN
    CREATE TRIGGER trg_cliente_updated_at
        BEFORE UPDATE ON cliente
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  3. VIVIENDA  (1-a-1 con cliente)
-- =============================================================

CREATE TABLE IF NOT EXISTS vivienda (
    id              UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id      UUID          NOT NULL UNIQUE REFERENCES cliente(id) ON DELETE CASCADE,
    tipo            tipo_vivienda NOT NULL DEFAULT 'propia',
    calle           VARCHAR(120)  NOT NULL,
    numero_exterior VARCHAR(10),
    numero_interior VARCHAR(10),
    colonia         VARCHAR(100)  NOT NULL,
    municipio       VARCHAR(100)  NOT NULL,
    estado          VARCHAR(80)   NOT NULL,
    codigo_postal   CHAR(5)       NOT NULL,
    referencia      TEXT,
    latitud         NUMERIC(10,7),
    longitud        NUMERIC(10,7),
    foto_url        TEXT,
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

DO $$ BEGIN
    CREATE TRIGGER trg_vivienda_updated_at
        BEFORE UPDATE ON vivienda
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  4. REFERENCIA PERSONAL
-- =============================================================

CREATE TABLE IF NOT EXISTS referencia_personal (
    id              UUID         PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id      UUID         NOT NULL REFERENCES cliente(id) ON DELETE CASCADE,
    nombre_completo VARCHAR(150) NOT NULL,
    parentesco      VARCHAR(60)  NOT NULL,
    telefono        VARCHAR(15)  NOT NULL,
    direccion       TEXT,
    created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_referencia_cliente ON referencia_personal (cliente_id);

-- =============================================================
--  5. AVAL
-- =============================================================

CREATE TABLE IF NOT EXISTS aval (
    id                 UUID        PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id         UUID        NOT NULL REFERENCES cliente(id) ON DELETE CASCADE,
    nombre             VARCHAR(80) NOT NULL,
    apellido_paterno   VARCHAR(60) NOT NULL,
    apellido_materno   VARCHAR(60),
    curp               CHAR(18),
    telefono_celular   VARCHAR(15) NOT NULL,
    telefono_adicional VARCHAR(15),
    direccion          TEXT        NOT NULL,
    foto_url           TEXT,
    activo             BOOLEAN     NOT NULL DEFAULT TRUE,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_aval_cliente ON aval (cliente_id);

DO $$ BEGIN
    CREATE TRIGGER trg_aval_updated_at
        BEFORE UPDATE ON aval
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  6. GARANTÍA
-- =============================================================

CREATE TABLE IF NOT EXISTS garantia (
    id             UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id     UUID            NOT NULL REFERENCES cliente(id) ON DELETE CASCADE,
    descripcion    VARCHAR(200)    NOT NULL,
    tipo           tipo_garantia   NOT NULL DEFAULT 'otro',
    valor_estimado NUMERIC(10,2)   NOT NULL CHECK (valor_estimado > 0),
    marca          VARCHAR(80),
    modelo         VARCHAR(80),
    numero_serie   VARCHAR(100),
    foto_url       TEXT,
    estado         estado_garantia NOT NULL DEFAULT 'libre',
    observaciones  TEXT,
    created_at     TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    updated_at     TIMESTAMPTZ     NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_garantia_cliente ON garantia (cliente_id);
CREATE INDEX IF NOT EXISTS ix_garantia_estado  ON garantia (estado);

DO $$ BEGIN
    CREATE TRIGGER trg_garantia_updated_at
        BEFORE UPDATE ON garantia
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  7. SOLICITUD DE CRÉDITO
-- =============================================================

CREATE TABLE IF NOT EXISTS solicitud_credito (
    id                     UUID             PRIMARY KEY DEFAULT gen_random_uuid(),
    cliente_id             UUID             NOT NULL REFERENCES cliente(id),
    empleado_id            UUID             NOT NULL REFERENCES empleado(id),
    garantia_id            UUID             NOT NULL REFERENCES garantia(id),
    aval_id                UUID             NOT NULL REFERENCES aval(id),
    monto_solicitado       NUMERIC(10,2)    NOT NULL CHECK (monto_solicitado > 0),
    plazo_semanas          SMALLINT         NOT NULL CHECK (plazo_semanas BETWEEN 1 AND 52),
    estado                 estado_solicitud NOT NULL DEFAULT 'pendiente',
    monto_aprobado         NUMERIC(10,2)    CHECK (monto_aprobado > 0),
    motivo_rechazo         TEXT,
    empleado_resolucion_id UUID             REFERENCES empleado(id),
    fecha_solicitud        TIMESTAMPTZ      NOT NULL DEFAULT NOW(),
    fecha_resolucion       TIMESTAMPTZ,
    idempotency_key        VARCHAR(64)      NOT NULL UNIQUE,
    created_at             TIMESTAMPTZ      NOT NULL DEFAULT NOW(),
    updated_at             TIMESTAMPTZ      NOT NULL DEFAULT NOW(),

    CONSTRAINT chk_monto_aprobado CHECK (
        (estado IN ('aprobada', 'aprobada_monto_menor') AND monto_aprobado IS NOT NULL)
        OR estado NOT IN ('aprobada', 'aprobada_monto_menor')
    )
);

CREATE INDEX IF NOT EXISTS ix_solicitud_cliente  ON solicitud_credito (cliente_id);
CREATE INDEX IF NOT EXISTS ix_solicitud_estado   ON solicitud_credito (estado);
CREATE INDEX IF NOT EXISTS ix_solicitud_idem_key ON solicitud_credito (idempotency_key);

DO $$ BEGIN
    CREATE TRIGGER trg_solicitud_updated_at
        BEFORE UPDATE ON solicitud_credito
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  8. CRÉDITO
-- =============================================================

CREATE TABLE IF NOT EXISTS credito (
    id                 UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    solicitud_id       UUID          NOT NULL UNIQUE REFERENCES solicitud_credito(id),
    cliente_id         UUID          NOT NULL REFERENCES cliente(id),
    empleado_id        UUID          NOT NULL REFERENCES empleado(id),
    monto_otorgado     NUMERIC(10,2) NOT NULL CHECK (monto_otorgado > 0),
    total_semanas      SMALLINT      NOT NULL CHECK (total_semanas > 0),
    monto_semanal      NUMERIC(10,2) NOT NULL CHECK (monto_semanal > 0),
    multa_por_cada_mil NUMERIC(8,2)  NOT NULL DEFAULT 50.00,
    hora_limite_pago   TIME          NOT NULL DEFAULT '05:30:00',
    fecha_inicio       DATE          NOT NULL,
    fecha_fin_estimada DATE          NOT NULL,
    fecha_fin_real     DATE,
    estado             estado_credito NOT NULL DEFAULT 'activo',
    cliente_cumplido   BOOLEAN       NOT NULL DEFAULT TRUE,
    semanas_castigo    SMALLINT      NOT NULL DEFAULT 0,
    semana_actual      SMALLINT      NOT NULL DEFAULT 1,
    es_renovacion      BOOLEAN       NOT NULL DEFAULT FALSE,
    credito_origen_id  UUID          REFERENCES credito(id),
    created_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_credito_cliente ON credito (cliente_id);
CREATE INDEX IF NOT EXISTS ix_credito_estado  ON credito (estado);
CREATE INDEX IF NOT EXISTS ix_credito_origen  ON credito (credito_origen_id)
    WHERE credito_origen_id IS NOT NULL;

DO $$ BEGIN
    CREATE TRIGGER trg_credito_updated_at
        BEFORE UPDATE ON credito
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  9. HISTORIAL DE ESTADOS DEL CRÉDITO
-- =============================================================

CREATE TABLE IF NOT EXISTS historial_estado_credito (
    id              UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    credito_id      UUID          NOT NULL REFERENCES credito(id) ON DELETE CASCADE,
    estado_anterior estado_credito,
    estado_nuevo    estado_credito NOT NULL,
    motivo          TEXT,
    empleado_id     UUID          REFERENCES empleado(id),
    created_at      TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_historial_credito ON historial_estado_credito (credito_id);

-- =============================================================
--  10. CRÉDITO-GARANTÍA
-- =============================================================

CREATE TABLE IF NOT EXISTS credito_garantia (
    id                UUID            PRIMARY KEY DEFAULT gen_random_uuid(),
    credito_id        UUID            NOT NULL REFERENCES credito(id) ON DELETE CASCADE,
    garantia_id       UUID            NOT NULL REFERENCES garantia(id),
    estado            estado_garantia NOT NULL DEFAULT 'en_credito',
    fecha_vinculacion TIMESTAMPTZ     NOT NULL DEFAULT NOW(),
    fecha_entrega     TIMESTAMPTZ,
    fecha_devolucion  TIMESTAMPTZ,
    observaciones     TEXT,

    UNIQUE (credito_id, garantia_id)
);

CREATE INDEX IF NOT EXISTS ix_cred_gar_credito  ON credito_garantia (credito_id);
CREATE INDEX IF NOT EXISTS ix_cred_gar_garantia ON credito_garantia (garantia_id);

-- =============================================================
--  11. PAGO PROGRAMADO
-- =============================================================

CREATE TABLE IF NOT EXISTS pago_programado (
    id            UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    credito_id    UUID          NOT NULL REFERENCES credito(id) ON DELETE CASCADE,
    numero_semana SMALLINT      NOT NULL CHECK (numero_semana > 0),
    fecha_limite  DATE          NOT NULL,
    monto_base    NUMERIC(10,2) NOT NULL,
    multa_aplicada NUMERIC(10,2) NOT NULL DEFAULT 0.00,
    total_a_pagar NUMERIC(10,2) GENERATED ALWAYS AS (monto_base + multa_aplicada) STORED,
    tipo          tipo_pago     NOT NULL DEFAULT 'normal',
    estado        estado_pago   NOT NULL DEFAULT 'pendiente',
    created_at    TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    updated_at    TIMESTAMPTZ   NOT NULL DEFAULT NOW(),

    UNIQUE (credito_id, numero_semana)
);

CREATE INDEX IF NOT EXISTS ix_pago_prog_credito ON pago_programado (credito_id);
CREATE INDEX IF NOT EXISTS ix_pago_prog_fecha   ON pago_programado (fecha_limite);
CREATE INDEX IF NOT EXISTS ix_pago_prog_estado  ON pago_programado (estado);

DO $$ BEGIN
    CREATE INDEX ix_pago_prog_hoy ON pago_programado (fecha_limite, estado)
        WHERE estado = 'pendiente';
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

DO $$ BEGIN
    CREATE TRIGGER trg_pago_prog_updated_at
        BEFORE UPDATE ON pago_programado
        FOR EACH ROW EXECUTE FUNCTION fn_set_updated_at();
EXCEPTION WHEN duplicate_object THEN NULL;
END $$;

-- =============================================================
--  12. PAGO REALIZADO
-- =============================================================

CREATE TABLE IF NOT EXISTS pago_realizado (
    id                 UUID          PRIMARY KEY DEFAULT gen_random_uuid(),
    pago_programado_id UUID          NOT NULL UNIQUE REFERENCES pago_programado(id),
    empleado_id        UUID          NOT NULL REFERENCES empleado(id),
    monto_pagado       NUMERIC(10,2) NOT NULL CHECK (monto_pagado > 0),
    fecha_hora_pago    TIMESTAMPTZ   NOT NULL DEFAULT NOW(),
    pago_tardio        BOOLEAN       NOT NULL DEFAULT FALSE,
    multa_cobrada      NUMERIC(10,2) NOT NULL DEFAULT 0.00,
    metodo_pago        metodo_pago   NOT NULL DEFAULT 'efectivo',
    observaciones      TEXT,
    idempotency_key    VARCHAR(64)   NOT NULL UNIQUE,
    created_at         TIMESTAMPTZ   NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS ix_pago_real_programado ON pago_realizado (pago_programado_id);
CREATE INDEX IF NOT EXISTS ix_pago_real_empleado   ON pago_realizado (empleado_id);
CREATE INDEX IF NOT EXISTS ix_pago_real_fecha      ON pago_realizado (fecha_hora_pago);

-- =============================================================
--  VISTAS  (CREATE OR REPLACE es idempotente)
-- =============================================================

CREATE OR REPLACE VIEW v_creditos_activos AS
SELECT
    c.id                                              AS credito_id,
    cl.id                                             AS cliente_id,
    cl.nombre || ' ' || cl.apellido_paterno           AS cliente_nombre,
    cl.telefono_celular,
    c.monto_otorgado,
    c.monto_semanal,
    c.total_semanas + c.semanas_castigo               AS total_semanas_final,
    c.semana_actual,
    c.fecha_inicio,
    c.fecha_fin_estimada,
    c.estado,
    c.cliente_cumplido,
    c.semanas_castigo,
    (c.cliente_cumplido AND c.semana_actual >= 9)     AS puede_renovar,
    COUNT(pp.id) FILTER (WHERE pp.estado = 'pendiente') AS pagos_pendientes,
    COUNT(pp.id) FILTER (WHERE pp.estado = 'fallido')   AS pagos_fallidos
FROM credito c
JOIN cliente cl ON cl.id = c.cliente_id
LEFT JOIN pago_programado pp ON pp.credito_id = c.id
WHERE c.estado NOT IN ('liquidado', 'cancelado')
GROUP BY c.id, cl.id;

CREATE OR REPLACE VIEW v_cobros_hoy AS
SELECT
    pp.id                                              AS pago_id,
    pp.credito_id,
    cl.nombre || ' ' || cl.apellido_paterno            AS cliente_nombre,
    cl.telefono_celular,
    pp.numero_semana,
    pp.fecha_limite,
    pp.monto_base,
    pp.total_a_pagar,
    pp.tipo,
    pp.estado,
    (pp.fecha_limite::TIMESTAMP + INTERVAL '5 hours 30 minutes') AS hora_limite_ts
FROM pago_programado pp
JOIN credito  c  ON c.id  = pp.credito_id
JOIN cliente  cl ON cl.id = c.cliente_id
WHERE pp.fecha_limite = CURRENT_DATE
  AND pp.estado = 'pendiente';

-- =============================================================
--  FUNCIONES  (CREATE OR REPLACE es idempotente)
-- =============================================================

CREATE OR REPLACE FUNCTION fn_generar_calendario_pagos(
    p_credito_id    UUID,
    p_fecha_inicio  DATE,
    p_semanas       SMALLINT,
    p_monto_semanal NUMERIC
)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_primer_viernes DATE;
    v_fecha_pago     DATE;
    i                SMALLINT;
BEGIN
    v_primer_viernes := p_fecha_inicio
        + ((5 - EXTRACT(DOW FROM p_fecha_inicio)::INT + 7) % 7) * INTERVAL '1 day';

    FOR i IN 1..p_semanas LOOP
        v_fecha_pago := v_primer_viernes + ((i - 1) * 7) * INTERVAL '1 day';
        INSERT INTO pago_programado (credito_id, numero_semana, fecha_limite, monto_base, tipo, estado)
        VALUES (p_credito_id, i, v_fecha_pago, p_monto_semanal, 'normal', 'pendiente');
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION fn_agregar_semana_castigo(
    p_credito_id UUID
)
RETURNS VOID LANGUAGE plpgsql AS $$
DECLARE
    v_credito       credito%ROWTYPE;
    v_ultima_semana SMALLINT;
    v_ultima_fecha  DATE;
BEGIN
    SELECT * INTO v_credito FROM credito WHERE id = p_credito_id FOR UPDATE;

    UPDATE credito
    SET cliente_cumplido = FALSE,
        semanas_castigo  = semanas_castigo + 1,
        estado           = 'en_castigo'
    WHERE id = p_credito_id;

    SELECT MAX(numero_semana), MAX(fecha_limite)
    INTO v_ultima_semana, v_ultima_fecha
    FROM pago_programado
    WHERE credito_id = p_credito_id;

    INSERT INTO pago_programado (credito_id, numero_semana, fecha_limite, monto_base, tipo, estado)
    VALUES (
        p_credito_id,
        v_ultima_semana + 1,
        v_ultima_fecha + INTERVAL '7 days',
        v_credito.monto_semanal,
        'castigo',
        'pendiente'
    );

    UPDATE credito
    SET fecha_fin_estimada = fecha_fin_estimada + INTERVAL '7 days'
    WHERE id = p_credito_id;

    INSERT INTO historial_estado_credito (credito_id, estado_anterior, estado_nuevo, motivo)
    VALUES (p_credito_id, v_credito.estado, 'en_castigo', 'Pago fallido — semana de castigo agregada');
END;
$$;

CREATE OR REPLACE FUNCTION fn_calcular_multa(
    p_monto_otorgado     NUMERIC,
    p_multa_por_cada_mil NUMERIC DEFAULT 50.00
)
RETURNS NUMERIC LANGUAGE sql IMMUTABLE AS $$
    SELECT FLOOR(p_monto_otorgado / 1000.0) * p_multa_por_cada_mil;
$$;

-- =============================================================
--  DATOS INICIALES  (INSERT solo si no existe)
-- =============================================================

INSERT INTO empleado (nombre, apellido_paterno, email, password_hash, cargo)
SELECT 'Admin', 'Sistema', 'admin@creditoambar.com',
       '$2a$12$placeholderHashCambiarEnProduccion....', 'Administrador'
WHERE NOT EXISTS (
    SELECT 1 FROM empleado WHERE email = 'admin@creditoambar.com'
);
