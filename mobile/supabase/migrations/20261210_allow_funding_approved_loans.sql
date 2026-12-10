CREATE OR REPLACE FUNCTION fund_loan(p_loan_id UUID, p_amount BIGINT)
RETURNS investments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_uid UUID := auth.uid();
    v_investor investor_profiles%ROWTYPE;
    v_verified BOOLEAN;
    v_loan loans%ROWTYPE;
    v_remaining BIGINT;
    v_new_funded BIGINT;
    v_investment investments%ROWTYPE;
    c_min_amount CONSTANT BIGINT := 100000;
    c_share CONSTANT NUMERIC := 0.5;
BEGIN
    IF v_uid IS NULL THEN
        RAISE EXCEPTION 'Sesi login tidak ditemukan.';
    END IF;

    SELECT * INTO v_investor FROM investor_profiles WHERE user_id = v_uid;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Profil investor tidak ditemukan.';
    END IF;
    SELECT is_verified INTO v_verified FROM users WHERE id = v_uid;
    IF NOT COALESCE(v_verified, false) THEN
        RAISE EXCEPTION 'Akun investor belum diverifikasi admin.';
    END IF;

    SELECT * INTO v_loan FROM loans WHERE id = p_loan_id FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pinjaman tidak ditemukan.';
    END IF;
    IF v_loan.status NOT IN ('pending', 'approved_disburse') THEN
        RAISE EXCEPTION 'Pinjaman ini sudah tidak membuka pendanaan.';
    END IF;

    v_remaining := v_loan.amount - COALESCE(v_loan.funded_amount, 0);
    IF v_remaining <= 0 THEN
        RAISE EXCEPTION 'Pinjaman ini sudah terpenuhi.';
    END IF;
    IF p_amount > v_remaining THEN
        RAISE EXCEPTION 'Nominal melebihi sisa kebutuhan pinjaman (maks %).', v_remaining;
    END IF;
    IF p_amount < LEAST(c_min_amount, v_remaining) THEN
        RAISE EXCEPTION 'Minimal pendanaan adalah %.', LEAST(c_min_amount, v_remaining);
    END IF;

    INSERT INTO investments (
        investor_id, loan_id, investment_code, amount, investor_share, annual_yield_rate
    ) VALUES (
        v_investor.id, v_loan.id,
        'INV-' || to_char(NOW(), 'YYYYMMDD') || '-' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 6),
        p_amount, c_share, ROUND(v_loan.monthly_interest_rate * 12 * c_share, 4)
    ) RETURNING * INTO v_investment;

    v_new_funded := COALESCE(v_loan.funded_amount, 0) + p_amount;

    UPDATE loans
       SET funded_amount = v_new_funded,
           status = CASE WHEN v_new_funded >= amount THEN 'active' ELSE status END,
           updated_at = NOW()
     WHERE id = v_loan.id;

    IF v_new_funded >= v_loan.amount THEN
        UPDATE loan_installments
           SET due_date = (CURRENT_DATE + (30 * installment_number)),
               status = CASE WHEN installment_number = 1 THEN 'due_soon' ELSE 'pending' END,
               tag = CASE WHEN installment_number = 1 THEN 'Due Soon' ELSE 'Scheduled' END,
               updated_at = NOW()
         WHERE loan_id = v_loan.id AND status <> 'paid';
    END IF;

    UPDATE investor_profiles
       SET total_invested = total_invested + p_amount,
           updated_at = NOW()
     WHERE id = v_investor.id;

    RETURN v_investment;
END;
$$;

REVOKE ALL ON FUNCTION fund_loan(UUID, BIGINT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION fund_loan(UUID, BIGINT) TO authenticated;
