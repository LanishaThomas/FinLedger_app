-- FinLedger Supabase PostgreSQL Cloud Schema & Row-Level Security (SRS Section 6.3)

-- Create Enum Types
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'transaction_type') THEN
        CREATE TYPE transaction_type AS ENUM ('income', 'expense', 'transfer');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'account_type') THEN
        CREATE TYPE account_type AS ENUM ('bank', 'cash', 'card', 'wallet', 'savings');
    END IF;
END$$;

-- ACCOUNTS TABLE
CREATE TABLE IF NOT EXISTS public.accounts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name VARCHAR(64) NOT NULL,
    type account_type NOT NULL DEFAULT 'bank',
    currency_code VARCHAR(3) NOT NULL DEFAULT 'USD',
    initial_balance_minor BIGINT NOT NULL DEFAULT 0,
    icon_key VARCHAR(64) NOT NULL DEFAULT 'account_bank',
    color_value BIGINT NOT NULL DEFAULT 4283336421,
    is_excluded_from_net_worth BOOLEAN NOT NULL DEFAULT FALSE,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE
);

-- CATEGORIES TABLE
CREATE TABLE IF NOT EXISTS public.categories (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name VARCHAR(64) NOT NULL,
    type VARCHAR(16) NOT NULL, -- 'income' or 'expense'
    icon_key VARCHAR(64) NOT NULL DEFAULT 'cat_shopping',
    color_value BIGINT NOT NULL DEFAULT 4284769675,
    is_archived BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE
);

-- TRANSACTIONS TABLE
CREATE TABLE IF NOT EXISTS public.transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    amount_minor BIGINT NOT NULL,
    type transaction_type NOT NULL,
    account_id UUID NOT NULL REFERENCES public.accounts(id) ON DELETE RESTRICT,
    to_account_id UUID REFERENCES public.accounts(id) ON DELETE RESTRICT,
    category_id UUID REFERENCES public.categories(id) ON DELETE SET NULL,
    timestamp TIMESTAMPTZ NOT NULL,
    note VARCHAR(255) DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE
);

-- BUDGETS TABLE
CREATE TABLE IF NOT EXISTS public.budgets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    category_id UUID NOT NULL REFERENCES public.categories(id) ON DELETE CASCADE,
    limit_amount_minor BIGINT NOT NULL,
    year_month VARCHAR(7) NOT NULL, -- YYYY-MM
    created_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT timezone('utc'::text, now()),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    CONSTRAINT unique_budget_per_month UNIQUE (user_id, category_id, year_month)
);

-- ROW LEVEL SECURITY (RLS) POLICIES
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.categories ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.budgets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can fully manage their own accounts" ON public.accounts;
CREATE POLICY "Users can fully manage their own accounts"
    ON public.accounts FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can fully manage their own categories" ON public.categories;
CREATE POLICY "Users can fully manage their own categories"
    ON public.categories FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can fully manage their own transactions" ON public.transactions;
CREATE POLICY "Users can fully manage their own transactions"
    ON public.transactions FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can fully manage their own budgets" ON public.budgets;
CREATE POLICY "Users can fully manage their own budgets"
    ON public.budgets FOR ALL
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

-- INDEXES FOR DELTA SYNC EFFICIENCY
CREATE INDEX IF NOT EXISTS idx_accounts_sync ON public.accounts(user_id, updated_at);
CREATE INDEX IF NOT EXISTS idx_categories_sync ON public.categories(user_id, updated_at);
CREATE INDEX IF NOT EXISTS idx_transactions_sync ON public.transactions(user_id, updated_at);
CREATE INDEX IF NOT EXISTS idx_budgets_sync ON public.budgets(user_id, updated_at);

-- PLAY STORE ACCOUNT & CLOUD DATA ERASURE RPC (SRS FR-07 & Section 3.3)
CREATE OR REPLACE FUNCTION public.erase_user_account_and_data()
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, auth
AS $$
DECLARE
    target_uid UUID := auth.uid();
BEGIN
    IF target_uid IS NULL THEN
        RAISE EXCEPTION 'Authentication required to erase account data.';
    END IF;

    DELETE FROM public.budgets WHERE user_id = target_uid;
    DELETE FROM public.transactions WHERE user_id = target_uid;
    DELETE FROM public.categories WHERE user_id = target_uid;
    DELETE FROM public.accounts WHERE user_id = target_uid;
    DELETE FROM auth.users WHERE id = target_uid;
END;
$$;

REVOKE ALL ON FUNCTION public.erase_user_account_and_data() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.erase_user_account_and_data() TO authenticated;
