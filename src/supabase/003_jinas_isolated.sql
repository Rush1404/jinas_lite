-- ═══════════════════════════════════════════════════════════════════════════
-- Migration 003: Jina's Lite — fully ISOLATED schema (all objects prefixed
-- `jinas_`) so it can share a Supabase project with another app (the ERP).
--
-- Self-contained: replaces 001/002 for the shared project. Do NOT run 001/002
-- there — they use generic names (products, orders, admins, is_admin()).
-- Safe to re-run. Touches nothing that isn't prefixed `jinas_`/`jinas-`.
-- Run in: Supabase Dashboard → SQL Editor.
-- ═══════════════════════════════════════════════════════════════════════════

-- ── Products ──────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS jinas_products (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sku           TEXT NOT NULL UNIQUE,
  name          TEXT NOT NULL,
  description   TEXT DEFAULT '',
  image_path    TEXT NOT NULL DEFAULT '',
  default_carat NUMERIC NOT NULL DEFAULT 0,
  gold_wt_18k   NUMERIC NOT NULL DEFAULT 0,
  gold_wt_14k   NUMERIC NOT NULL DEFAULT 0,
  diamond_wt    NUMERIC NOT NULL DEFAULT 0,
  silver_925    NUMERIC NOT NULL DEFAULT 0,
  price         NUMERIC NOT NULL DEFAULT 0,
  size          NUMERIC NOT NULL DEFAULT 0,
  category      TEXT NOT NULL,
  sub_category  TEXT NOT NULL,
  gender        TEXT DEFAULT 'WOMEN' CHECK (gender IN ('WOMEN','MEN','UNISEX')),
  is_active     BOOLEAN DEFAULT TRUE,
  sort_order    INT DEFAULT 0,
  created_at    TIMESTAMPTZ DEFAULT NOW(),
  updated_at    TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_jinas_products_gender ON jinas_products(gender) WHERE is_active = TRUE;
CREATE INDEX IF NOT EXISTS idx_jinas_products_active ON jinas_products(is_active);
CREATE INDEX IF NOT EXISTS idx_jinas_products_sort   ON jinas_products(sort_order);

CREATE TABLE IF NOT EXISTS jinas_product_carat_options (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id  UUID NOT NULL REFERENCES jinas_products(id) ON DELETE CASCADE,
  carat_value NUMERIC NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_jinas_carat_product ON jinas_product_carat_options(product_id);

CREATE TABLE IF NOT EXISTS jinas_product_images (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id  UUID NOT NULL REFERENCES jinas_products(id) ON DELETE CASCADE,
  image_path  TEXT NOT NULL,
  is_primary  BOOLEAN DEFAULT FALSE,
  sort_order  INT DEFAULT 0,
  color       TEXT,
  created_at  TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_jinas_images_product ON jinas_product_images(product_id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_jinas_images_one_primary
  ON jinas_product_images(product_id) WHERE is_primary = TRUE;

-- ── Orders ────────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS jinas_orders (
  id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id           UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  email             TEXT NOT NULL,
  status            TEXT NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending','paid','shipped','fulfilled','cancelled','refunded')),
  subtotal_cents    INT NOT NULL,
  tax_cents         INT NOT NULL DEFAULT 0,
  shipping_cents    INT NOT NULL DEFAULT 0,
  total_cents       INT NOT NULL,
  currency          TEXT NOT NULL DEFAULT 'USD',
  shipping_name     TEXT,
  shipping_addr1    TEXT,
  shipping_addr2    TEXT,
  shipping_city     TEXT,
  shipping_region   TEXT,
  shipping_postal   TEXT,
  shipping_country  TEXT,
  payment_intent_id TEXT,
  payment_method    TEXT DEFAULT 'mock',
  created_at        TIMESTAMPTZ DEFAULT NOW(),
  updated_at        TIMESTAMPTZ DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_jinas_orders_user   ON jinas_orders(user_id);
CREATE INDEX IF NOT EXISTS idx_jinas_orders_email  ON jinas_orders(email);
CREATE INDEX IF NOT EXISTS idx_jinas_orders_status ON jinas_orders(status);

CREATE TABLE IF NOT EXISTS jinas_order_items (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id         UUID NOT NULL REFERENCES jinas_orders(id) ON DELETE CASCADE,
  product_id       UUID REFERENCES jinas_products(id) ON DELETE SET NULL,
  sku              TEXT NOT NULL,
  name             TEXT NOT NULL,
  unit_price_cents INT NOT NULL,
  quantity         INT NOT NULL CHECK (quantity > 0),
  image_path       TEXT
);
CREATE INDEX IF NOT EXISTS idx_jinas_order_items_order ON jinas_order_items(order_id);

-- ── Admin allow-list ──────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS jinas_admins (
  user_id    UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

CREATE OR REPLACE FUNCTION jinas_is_admin() RETURNS BOOLEAN
LANGUAGE SQL SECURITY DEFINER STABLE SET search_path = public AS $$
  SELECT EXISTS (SELECT 1 FROM public.jinas_admins WHERE user_id = auth.uid());
$$;

-- ── Row Level Security ────────────────────────────────────────────────────
ALTER TABLE jinas_products             ENABLE ROW LEVEL SECURITY;
ALTER TABLE jinas_product_carat_options ENABLE ROW LEVEL SECURITY;
ALTER TABLE jinas_product_images       ENABLE ROW LEVEL SECURITY;
ALTER TABLE jinas_orders               ENABLE ROW LEVEL SECURITY;
ALTER TABLE jinas_order_items          ENABLE ROW LEVEL SECURITY;
ALTER TABLE jinas_admins               ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "jinas read products"      ON jinas_products;
DROP POLICY IF EXISTS "jinas write products"     ON jinas_products;
DROP POLICY IF EXISTS "jinas read carats"        ON jinas_product_carat_options;
DROP POLICY IF EXISTS "jinas write carats"       ON jinas_product_carat_options;
DROP POLICY IF EXISTS "jinas read images"        ON jinas_product_images;
DROP POLICY IF EXISTS "jinas write images"       ON jinas_product_images;
DROP POLICY IF EXISTS "jinas read own orders"    ON jinas_orders;
DROP POLICY IF EXISTS "jinas insert orders"      ON jinas_orders;
DROP POLICY IF EXISTS "jinas update orders"      ON jinas_orders;
DROP POLICY IF EXISTS "jinas read own items"     ON jinas_order_items;
DROP POLICY IF EXISTS "jinas insert items"       ON jinas_order_items;
DROP POLICY IF EXISTS "jinas read admin list"    ON jinas_admins;

CREATE POLICY "jinas read products"  ON jinas_products FOR SELECT USING (is_active = TRUE OR jinas_is_admin());
CREATE POLICY "jinas write products" ON jinas_products FOR ALL USING (jinas_is_admin()) WITH CHECK (jinas_is_admin());

CREATE POLICY "jinas read carats"  ON jinas_product_carat_options FOR SELECT USING (TRUE);
CREATE POLICY "jinas write carats" ON jinas_product_carat_options FOR ALL USING (jinas_is_admin()) WITH CHECK (jinas_is_admin());

CREATE POLICY "jinas read images"  ON jinas_product_images FOR SELECT USING (TRUE);
CREATE POLICY "jinas write images" ON jinas_product_images FOR ALL USING (jinas_is_admin()) WITH CHECK (jinas_is_admin());

CREATE POLICY "jinas read own orders" ON jinas_orders FOR SELECT USING (auth.uid() = user_id OR jinas_is_admin());
CREATE POLICY "jinas insert orders"   ON jinas_orders FOR INSERT WITH CHECK (TRUE);
CREATE POLICY "jinas update orders"   ON jinas_orders FOR UPDATE USING (jinas_is_admin());

CREATE POLICY "jinas read own items" ON jinas_order_items FOR SELECT USING (
  EXISTS (SELECT 1 FROM jinas_orders o WHERE o.id = order_id AND (o.user_id = auth.uid() OR jinas_is_admin()))
);
CREATE POLICY "jinas insert items" ON jinas_order_items FOR INSERT WITH CHECK (TRUE);

-- A user may see their own admin row (authStore checks this).
CREATE POLICY "jinas read admin list" ON jinas_admins FOR SELECT USING (user_id = auth.uid() OR jinas_is_admin());

-- ── Storage: separate bucket ──────────────────────────────────────────────
INSERT INTO storage.buckets (id, name, public)
VALUES ('jinas-product-images', 'jinas-product-images', TRUE)
ON CONFLICT (id) DO UPDATE SET public = TRUE;

DROP POLICY IF EXISTS "jinas storage read"   ON storage.objects;
DROP POLICY IF EXISTS "jinas storage insert" ON storage.objects;
DROP POLICY IF EXISTS "jinas storage update" ON storage.objects;
DROP POLICY IF EXISTS "jinas storage delete" ON storage.objects;

CREATE POLICY "jinas storage read"   ON storage.objects FOR SELECT USING (bucket_id = 'jinas-product-images');
CREATE POLICY "jinas storage insert" ON storage.objects FOR INSERT WITH CHECK (bucket_id = 'jinas-product-images' AND jinas_is_admin());
CREATE POLICY "jinas storage update" ON storage.objects FOR UPDATE USING (bucket_id = 'jinas-product-images' AND jinas_is_admin());
CREATE POLICY "jinas storage delete" ON storage.objects FOR DELETE USING (bucket_id = 'jinas-product-images' AND jinas_is_admin());

-- ── After signing up in the app, make yourself admin: ─────────────────────
-- INSERT INTO jinas_admins (user_id)
--   SELECT id FROM auth.users WHERE email = 'YOUR_EMAIL' ON CONFLICT DO NOTHING;
