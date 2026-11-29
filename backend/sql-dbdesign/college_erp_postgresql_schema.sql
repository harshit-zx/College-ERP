-- CollegeERP: PostgreSQL baseline schema
-- Target: PostgreSQL 15+
-- Architecture: shared multi-tenant database, one college membership per user,
-- university admins with explicitly granted read access, RLS for college-owned data.
--
-- IMPORTANT DEPLOYMENT NOTES
-- 1. Run migrations as a schema-owner/migration role, not the application role.
-- 2. Create a separate application role that is NOT SUPERUSER and has no BYPASSRLS.
-- 3. The Go API must set app.user_id, app.college_id, app.university_id and
--    app.is_platform_admin transaction-locally using set_config(..., true).
-- 4. Never trust tenant IDs supplied by the browser. Derive context from verified auth.
-- 5. Review gateway webhook signature verification and payment state transitions in Go.

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ---------------------------------------------------------------------------
-- 1. PLATFORM / IDENTITY
-- ---------------------------------------------------------------------------

CREATE TABLE universities (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(200) NOT NULL,
    code VARCHAR(50) NOT NULL UNIQUE,
    email VARCHAR(255),
    website VARCHAR(255),
    address TEXT,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive','suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE colleges (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name VARCHAR(200) NOT NULL,
    code VARCHAR(50) NOT NULL UNIQUE,
    email VARCHAR(255),
    phone VARCHAR(30),
    website VARCHAR(255),
    address TEXT,
    city VARCHAR(100),
    state VARCHAR(100),
    country VARCHAR(100) NOT NULL DEFAULT 'India',
    timezone VARCHAR(60) NOT NULL DEFAULT 'Asia/Kolkata',
    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','active','inactive','suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE college_affiliations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    university_id UUID NOT NULL REFERENCES universities(id),
    affiliation_number VARCHAR(100),
    valid_from DATE,
    valid_until DATE,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('pending','active','expired','revoked')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (valid_until IS NULL OR valid_from IS NULL OR valid_until >= valid_from),
    UNIQUE (college_id, university_id),
    UNIQUE (college_id, id)
);

CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    full_name VARCHAR(160) NOT NULL,
    email VARCHAR(255) NOT NULL,
    phone VARCHAR(30),
    password_hash TEXT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','invited','locked','disabled')),
    email_verified_at TIMESTAMPTZ,
    last_login_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX uq_users_email_lower ON users (lower(email));

CREATE TABLE roles (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    scope VARCHAR(20) NOT NULL CHECK (scope IN ('platform','university','college')),
    code VARCHAR(60) NOT NULL,
    name VARCHAR(100) NOT NULL,
    description TEXT,
    is_system BOOLEAN NOT NULL DEFAULT true,
    UNIQUE (scope, code),
    UNIQUE (scope, id)
);

CREATE TABLE permissions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code VARCHAR(100) NOT NULL UNIQUE,
    description TEXT
);

CREATE TABLE role_permissions (
    role_id UUID NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    permission_id UUID NOT NULL REFERENCES permissions(id) ON DELETE CASCADE,
    PRIMARY KEY (role_id, permission_id)
);

-- Exactly one college membership per user. A college admin/faculty/student
-- account cannot be attached to a second college through this table.
CREATE TABLE college_users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    user_id UUID NOT NULL UNIQUE REFERENCES users(id),
    role_id UUID NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('invited','active','suspended','left')),
    joined_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (role_id) REFERENCES roles(id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, user_id)
);

-- University Admin membership is separate from college membership.
-- A university admin can belong to one or more universities if required,
-- but does not become a college member.
CREATE TABLE university_users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    university_id UUID NOT NULL REFERENCES universities(id),
    user_id UUID NOT NULL REFERENCES users(id),
    role_id UUID NOT NULL REFERENCES roles(id),
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('invited','active','suspended')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (university_id, user_id),
    UNIQUE (university_id, id)
);

-- Explicit per-college authorization for university administrators.
-- Default access is read-only. More sensitive permissions should be
-- separately granted by the platform/university governance workflow.
CREATE TABLE university_college_access (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    university_id UUID NOT NULL,
    university_user_id UUID NOT NULL,
    college_id UUID NOT NULL,
    can_view_students BOOLEAN NOT NULL DEFAULT false,
    can_view_academics BOOLEAN NOT NULL DEFAULT true,
    can_view_finance BOOLEAN NOT NULL DEFAULT false,
    can_view_examinations BOOLEAN NOT NULL DEFAULT true,
    can_manage_affiliation BOOLEAN NOT NULL DEFAULT false,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','revoked')),
    granted_by UUID REFERENCES users(id),
    granted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (university_id, university_user_id)
        REFERENCES university_users(university_id, id),
    FOREIGN KEY (college_id, university_id)
        REFERENCES college_affiliations(college_id, university_id),
    UNIQUE (university_user_id, college_id)
);

-- ---------------------------------------------------------------------------
-- 2. SAAS SUBSCRIPTIONS / PLATFORM SETTINGS
-- ---------------------------------------------------------------------------

CREATE TABLE subscription_plans (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    code VARCHAR(50) NOT NULL UNIQUE,
    name VARCHAR(100) NOT NULL,
    description TEXT,
    price_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (price_amount >= 0),
    currency CHAR(3) NOT NULL DEFAULT 'INR',
    billing_interval VARCHAR(20) NOT NULL DEFAULT 'monthly'
        CHECK (billing_interval IN ('monthly','yearly')),
    max_students INTEGER CHECK (max_students IS NULL OR max_students >= 0),
    max_staff INTEGER CHECK (max_staff IS NULL OR max_staff >= 0),
    features JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT true,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE college_subscriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    plan_id UUID NOT NULL REFERENCES subscription_plans(id),
    status VARCHAR(20) NOT NULL DEFAULT 'trial'
        CHECK (status IN ('trial','active','past_due','cancelled','expired')),
    starts_at TIMESTAMPTZ NOT NULL,
    ends_at TIMESTAMPTZ,
    trial_ends_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_college_subscriptions_college
    ON college_subscriptions(college_id, created_at DESC);

CREATE TABLE platform_settings (
    key VARCHAR(120) PRIMARY KEY,
    value JSONB NOT NULL,
    updated_by UUID REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ---------------------------------------------------------------------------
-- 3. ACADEMIC STRUCTURE
-- ---------------------------------------------------------------------------

CREATE TABLE academic_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    name VARCHAR(20) NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NOT NULL,
    is_current BOOLEAN NOT NULL DEFAULT false,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('planned','active','completed','archived')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (college_id, id),
    UNIQUE (college_id, name),
    CHECK (end_date > start_date)
);
CREATE UNIQUE INDEX uq_one_current_session_per_college
    ON academic_sessions(college_id) WHERE is_current = true;

CREATE TABLE departments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    name VARCHAR(150) NOT NULL,
    code VARCHAR(30) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (college_id, id),
    UNIQUE (college_id, code)
);

CREATE TABLE courses (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    department_id UUID,
    course_code VARCHAR(40) NOT NULL,
    name VARCHAR(180) NOT NULL,
    degree_type VARCHAR(30) NOT NULL
        CHECK (degree_type IN ('undergraduate','postgraduate','diploma','doctoral','certificate','other')),
    duration_years NUMERIC(3,1),
    total_semesters SMALLINT CHECK (total_semesters IS NULL OR total_semesters > 0),
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive','under_review')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, department_id)
        REFERENCES departments(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, course_code)
);

CREATE TABLE branches (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    course_id UUID NOT NULL,
    branch_code VARCHAR(40) NOT NULL,
    name VARCHAR(150) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive')),
    FOREIGN KEY (college_id, course_id)
        REFERENCES courses(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, course_id, branch_code)
);

CREATE TABLE semesters (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    course_id UUID NOT NULL,
    semester_number SMALLINT NOT NULL CHECK (semester_number > 0),
    name VARCHAR(80),
    FOREIGN KEY (college_id, course_id)
        REFERENCES courses(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, course_id, semester_number)
);

CREATE TABLE subjects (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    course_id UUID NOT NULL,
    semester_id UUID NOT NULL,
    subject_code VARCHAR(40) NOT NULL,
    name VARCHAR(180) NOT NULL,
    credits NUMERIC(4,1) CHECK (credits IS NULL OR credits >= 0),
    max_marks NUMERIC(7,2) NOT NULL DEFAULT 100 CHECK (max_marks > 0),
    passing_marks NUMERIC(7,2) NOT NULL DEFAULT 40 CHECK (passing_marks >= 0),
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive')),
    FOREIGN KEY (college_id, course_id)
        REFERENCES courses(college_id, id),
    FOREIGN KEY (college_id, semester_id)
        REFERENCES semesters(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, course_id, subject_code),
    CHECK (passing_marks <= max_marks)
);

-- ---------------------------------------------------------------------------
-- 4. STUDENTS / GUARDIANS / ENROLLMENT HISTORY
-- ---------------------------------------------------------------------------

CREATE TABLE students (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    user_id UUID UNIQUE REFERENCES users(id),
    enrollment_number VARCHAR(100) NOT NULL,
    full_name VARCHAR(160) NOT NULL,
    email VARCHAR(255),
    phone VARCHAR(30),
    date_of_birth DATE,
    gender VARCHAR(30),
    admission_date DATE,
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive','suspended','graduated','withdrawn')),
    address TEXT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (college_id, id),
    UNIQUE (college_id, enrollment_number)
);

-- Student portal identity is linked through students.user_id. College membership
-- uniqueness is enforced separately in college_users.

CREATE TABLE student_guardians (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    student_id UUID NOT NULL,
    full_name VARCHAR(160) NOT NULL,
    relationship VARCHAR(50),
    phone VARCHAR(30),
    email VARCHAR(255),
    address TEXT,
    is_primary BOOLEAN NOT NULL DEFAULT false,
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id)
        ON DELETE CASCADE,
    UNIQUE (college_id, id)
);

CREATE TABLE student_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    student_id UUID NOT NULL,
    document_type VARCHAR(80) NOT NULL,
    file_name VARCHAR(255) NOT NULL,
    storage_key TEXT NOT NULL,
    verification_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (verification_status IN ('pending','verified','rejected')),
    uploaded_by UUID REFERENCES users(id),
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id)
);

-- Each course/session change creates a new enrollment row; do not overwrite
-- the student's prior course, branch, semester or academic session.
CREATE TABLE student_enrollments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    student_id UUID NOT NULL,
    academic_session_id UUID NOT NULL,
    course_id UUID NOT NULL,
    branch_id UUID,
    semester_id UUID,
    enrollment_status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (enrollment_status IN ('active','completed','transferred','withdrawn','cancelled')),
    start_date DATE NOT NULL,
    end_date DATE,
    change_reason TEXT,
    previous_enrollment_id UUID,
    created_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id),
    FOREIGN KEY (college_id, academic_session_id)
        REFERENCES academic_sessions(college_id, id),
    FOREIGN KEY (college_id, course_id) REFERENCES courses(college_id, id),
    FOREIGN KEY (college_id, branch_id) REFERENCES branches(college_id, id),
    FOREIGN KEY (college_id, semester_id) REFERENCES semesters(college_id, id),
    FOREIGN KEY (college_id, previous_enrollment_id)
        REFERENCES student_enrollments(college_id, id),
    UNIQUE (college_id, id),
    CHECK (end_date IS NULL OR end_date >= start_date)
);
CREATE INDEX idx_student_enrollments_student
    ON student_enrollments(college_id, student_id, start_date DESC);

-- ---------------------------------------------------------------------------
-- 5. FACULTY
-- ---------------------------------------------------------------------------

CREATE TABLE faculty (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    user_id UUID UNIQUE REFERENCES users(id),
    employee_number VARCHAR(80) NOT NULL,
    full_name VARCHAR(160) NOT NULL,
    email VARCHAR(255),
    phone VARCHAR(30),
    designation VARCHAR(100),
    qualification TEXT,
    joining_date DATE,
    employment_status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (employment_status IN ('active','on_leave','resigned','retired')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (college_id, id),
    UNIQUE (college_id, employee_number)
);

CREATE TABLE faculty_departments (
    college_id UUID NOT NULL,
    faculty_id UUID NOT NULL,
    department_id UUID NOT NULL,
    is_primary BOOLEAN NOT NULL DEFAULT false,
    assigned_at DATE NOT NULL DEFAULT CURRENT_DATE,
    PRIMARY KEY (college_id, faculty_id, department_id),
    FOREIGN KEY (college_id, faculty_id) REFERENCES faculty(college_id, id),
    FOREIGN KEY (college_id, department_id) REFERENCES departments(college_id, id)
);

CREATE TABLE faculty_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    faculty_id UUID NOT NULL,
    document_type VARCHAR(80) NOT NULL,
    file_name VARCHAR(255) NOT NULL,
    storage_key TEXT NOT NULL,
    uploaded_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, faculty_id) REFERENCES faculty(college_id, id)
);

-- ---------------------------------------------------------------------------
-- 6. ADMISSIONS
-- ---------------------------------------------------------------------------

CREATE TABLE admission_applications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    application_number VARCHAR(80) NOT NULL,
    academic_session_id UUID NOT NULL,
    applicant_name VARCHAR(160) NOT NULL,
    email VARCHAR(255),
    phone VARCHAR(30),
    date_of_birth DATE,
    course_id UUID NOT NULL,
    branch_id UUID,
    status VARCHAR(25) NOT NULL DEFAULT 'submitted'
        CHECK (status IN ('draft','submitted','under_review','documents_pending','approved','rejected','withdrawn')),
    submitted_at TIMESTAMPTZ,
    reviewed_by UUID REFERENCES users(id),
    reviewed_at TIMESTAMPTZ,
    remarks TEXT,
    converted_student_id UUID,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, academic_session_id)
        REFERENCES academic_sessions(college_id, id),
    FOREIGN KEY (college_id, course_id) REFERENCES courses(college_id, id),
    FOREIGN KEY (college_id, branch_id) REFERENCES branches(college_id, id),
    FOREIGN KEY (college_id, converted_student_id) REFERENCES students(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, application_number)
);

CREATE TABLE admission_documents (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    application_id UUID NOT NULL,
    document_type VARCHAR(80) NOT NULL,
    file_name VARCHAR(255) NOT NULL,
    storage_key TEXT NOT NULL,
    verification_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (verification_status IN ('pending','verified','rejected')),
    reviewed_by UUID REFERENCES users(id),
    reviewed_at TIMESTAMPTZ,
    FOREIGN KEY (college_id, application_id)
        REFERENCES admission_applications(college_id, id)
);

CREATE TABLE admission_status_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    application_id UUID NOT NULL,
    old_status VARCHAR(25),
    new_status VARCHAR(25) NOT NULL,
    changed_by UUID REFERENCES users(id),
    remarks TEXT,
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, application_id)
        REFERENCES admission_applications(college_id, id)
);

-- ---------------------------------------------------------------------------
-- 7. ATTENDANCE
-- ---------------------------------------------------------------------------

CREATE TABLE attendance_sessions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    academic_session_id UUID NOT NULL,
    course_id UUID NOT NULL,
    semester_id UUID,
    subject_id UUID,
    faculty_id UUID,
    attendance_date DATE NOT NULL,
    period_number SMALLINT,
    session_type VARCHAR(20) NOT NULL DEFAULT 'class'
        CHECK (session_type IN ('class','lab','lecture','other')),
    created_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, academic_session_id)
        REFERENCES academic_sessions(college_id, id),
    FOREIGN KEY (college_id, course_id) REFERENCES courses(college_id, id),
    FOREIGN KEY (college_id, semester_id) REFERENCES semesters(college_id, id),
    FOREIGN KEY (college_id, subject_id) REFERENCES subjects(college_id, id),
    FOREIGN KEY (college_id, faculty_id) REFERENCES faculty(college_id, id),
    UNIQUE (college_id, id)
);
CREATE INDEX idx_attendance_sessions_date
    ON attendance_sessions(college_id, attendance_date);

CREATE TABLE attendance_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    attendance_session_id UUID NOT NULL,
    student_id UUID NOT NULL,
    status VARCHAR(15) NOT NULL
        CHECK (status IN ('present','absent','late','excused')),
    remarks TEXT,
    marked_by UUID REFERENCES users(id),
    marked_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, attendance_session_id)
        REFERENCES attendance_sessions(college_id, id),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id),
    UNIQUE (college_id, attendance_session_id, student_id)
);

-- ---------------------------------------------------------------------------
-- 8. FEES / ONLINE PAYMENT GATEWAYS
-- ---------------------------------------------------------------------------

CREATE TABLE fee_structures (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    academic_session_id UUID NOT NULL,
    course_id UUID NOT NULL,
    name VARCHAR(150) NOT NULL,
    total_amount NUMERIC(12,2) NOT NULL CHECK (total_amount >= 0),
    currency CHAR(3) NOT NULL DEFAULT 'INR',
    status VARCHAR(20) NOT NULL DEFAULT 'active'
        CHECK (status IN ('active','inactive')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, academic_session_id)
        REFERENCES academic_sessions(college_id, id),
    FOREIGN KEY (college_id, course_id) REFERENCES courses(college_id, id),
    UNIQUE (college_id, id)
);

CREATE TABLE fee_structure_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    fee_structure_id UUID NOT NULL,
    item_name VARCHAR(120) NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    FOREIGN KEY (college_id, fee_structure_id)
        REFERENCES fee_structures(college_id, id)
);

CREATE TABLE fee_invoices (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    student_id UUID NOT NULL,
    fee_structure_id UUID,
    invoice_number VARCHAR(80) NOT NULL,
    issue_date DATE NOT NULL DEFAULT CURRENT_DATE,
    due_date DATE,
    subtotal NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (subtotal >= 0),
    discount_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
    tax_amount NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (tax_amount >= 0),
    total_amount NUMERIC(12,2) NOT NULL CHECK (total_amount >= 0),
    status VARCHAR(20) NOT NULL DEFAULT 'unpaid'
        CHECK (status IN ('draft','unpaid','partially_paid','paid','overdue','cancelled')),
    notes TEXT,
    created_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id),
    FOREIGN KEY (college_id, fee_structure_id) REFERENCES fee_structures(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, invoice_number),
    CHECK (total_amount = subtotal - discount_amount + tax_amount)
);
CREATE INDEX idx_fee_invoices_student ON fee_invoices(college_id, student_id);
CREATE INDEX idx_fee_invoices_due ON fee_invoices(college_id, due_date, status);

CREATE TABLE fee_invoice_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    invoice_id UUID NOT NULL,
    description VARCHAR(180) NOT NULL,
    quantity NUMERIC(10,2) NOT NULL DEFAULT 1 CHECK (quantity > 0),
    unit_amount NUMERIC(12,2) NOT NULL CHECK (unit_amount >= 0),
    line_total NUMERIC(12,2) NOT NULL CHECK (line_total >= 0),
    FOREIGN KEY (college_id, invoice_id) REFERENCES fee_invoices(college_id, id)
);

-- A payment is a financial record. Never overwrite successful payment data;
-- use refunds/reversals and reconciliation records.
CREATE TABLE fee_payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    student_id UUID NOT NULL,
    payment_number VARCHAR(80) NOT NULL,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    currency CHAR(3) NOT NULL DEFAULT 'INR',
    method VARCHAR(30) NOT NULL
        CHECK (method IN ('cash','bank_transfer','upi','card','netbanking','gateway','cheque','other')),
    status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending','successful','failed','cancelled','refunded','partially_refunded')),
    paid_at TIMESTAMPTZ,
    received_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, payment_number)
);
CREATE INDEX idx_fee_payments_student ON fee_payments(college_id, student_id, created_at DESC);

CREATE TABLE fee_payment_allocations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    payment_id UUID NOT NULL,
    invoice_id UUID NOT NULL,
    allocated_amount NUMERIC(12,2) NOT NULL CHECK (allocated_amount > 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, payment_id) REFERENCES fee_payments(college_id, id),
    FOREIGN KEY (college_id, invoice_id) REFERENCES fee_invoices(college_id, id),
    UNIQUE (college_id, payment_id, invoice_id)
);

CREATE TABLE payment_gateway_accounts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    provider VARCHAR(40) NOT NULL
        CHECK (provider IN ('razorpay','cashfree','stripe','other')),
    merchant_account_ref VARCHAR(180),
    encrypted_credentials JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_active BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (college_id, id)
);

CREATE TABLE payment_gateway_transactions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    payment_id UUID NOT NULL,
    gateway_account_id UUID NOT NULL,
    provider_order_id VARCHAR(180),
    provider_payment_id VARCHAR(180),
    provider_signature_verified BOOLEAN NOT NULL DEFAULT false,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    currency CHAR(3) NOT NULL DEFAULT 'INR',
    status VARCHAR(25) NOT NULL DEFAULT 'created'
        CHECK (status IN ('created','authorized','captured','failed','cancelled','refunded')),
    raw_response JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, payment_id) REFERENCES fee_payments(college_id, id),
    FOREIGN KEY (college_id, gateway_account_id)
        REFERENCES payment_gateway_accounts(college_id, id),
    UNIQUE (college_id, id)
);
CREATE UNIQUE INDEX uq_gateway_provider_payment
    ON payment_gateway_transactions(gateway_account_id, provider_payment_id)
    WHERE provider_payment_id IS NOT NULL;
CREATE UNIQUE INDEX uq_gateway_provider_order
    ON payment_gateway_transactions(gateway_account_id, provider_order_id)
    WHERE provider_order_id IS NOT NULL;

CREATE TABLE payment_gateway_webhook_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    gateway_account_id UUID NOT NULL,
    provider_event_id VARCHAR(180) NOT NULL,
    event_type VARCHAR(120) NOT NULL,
    signature_valid BOOLEAN NOT NULL,
    payload JSONB NOT NULL,
    processing_status VARCHAR(20) NOT NULL DEFAULT 'received'
        CHECK (processing_status IN ('received','processed','failed','ignored')),
    received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    processed_at TIMESTAMPTZ,
    FOREIGN KEY (college_id, gateway_account_id)
        REFERENCES payment_gateway_accounts(college_id, id),
    UNIQUE (gateway_account_id, provider_event_id)
);

CREATE TABLE fee_refunds (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    payment_id UUID NOT NULL,
    gateway_transaction_id UUID,
    amount NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    reason TEXT,
    status VARCHAR(20) NOT NULL DEFAULT 'requested'
        CHECK (status IN ('requested','processing','successful','failed','rejected')),
    provider_refund_id VARCHAR(180),
    requested_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, payment_id) REFERENCES fee_payments(college_id, id),
    FOREIGN KEY (college_id, gateway_transaction_id)
        REFERENCES payment_gateway_transactions(college_id, id)
);

-- ---------------------------------------------------------------------------
-- 9. EXAMINATIONS
-- ---------------------------------------------------------------------------

CREATE TABLE exams (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL REFERENCES colleges(id),
    academic_session_id UUID NOT NULL,
    course_id UUID NOT NULL,
    semester_id UUID,
    name VARCHAR(160) NOT NULL,
    exam_type VARCHAR(30) NOT NULL DEFAULT 'semester'
        CHECK (exam_type IN ('internal','practical','semester','supplementary','entrance','other')),
    start_date DATE,
    end_date DATE,
    status VARCHAR(20) NOT NULL DEFAULT 'draft'
        CHECK (status IN ('draft','scheduled','ongoing','completed','published','cancelled')),
    created_by UUID REFERENCES users(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, academic_session_id)
        REFERENCES academic_sessions(college_id, id),
    FOREIGN KEY (college_id, course_id) REFERENCES courses(college_id, id),
    FOREIGN KEY (college_id, semester_id) REFERENCES semesters(college_id, id),
    UNIQUE (college_id, id),
    CHECK (end_date IS NULL OR start_date IS NULL OR end_date >= start_date)
);

CREATE TABLE exam_subjects (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    exam_id UUID NOT NULL,
    subject_id UUID NOT NULL,
    exam_date DATE,
    start_time TIME,
    end_time TIME,
    room VARCHAR(80),
    max_marks NUMERIC(7,2) NOT NULL CHECK (max_marks > 0),
    passing_marks NUMERIC(7,2) NOT NULL CHECK (passing_marks >= 0),
    FOREIGN KEY (college_id, exam_id) REFERENCES exams(college_id, id),
    FOREIGN KEY (college_id, subject_id) REFERENCES subjects(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, exam_id, subject_id),
    CHECK (passing_marks <= max_marks),
    CHECK (end_time IS NULL OR start_time IS NULL OR end_time > start_time)
);

CREATE TABLE exam_registrations (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    exam_id UUID NOT NULL,
    student_id UUID NOT NULL,
    registration_number VARCHAR(80),
    status VARCHAR(20) NOT NULL DEFAULT 'registered'
        CHECK (status IN ('registered','approved','blocked','withdrawn')),
    registered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    FOREIGN KEY (college_id, exam_id) REFERENCES exams(college_id, id),
    FOREIGN KEY (college_id, student_id) REFERENCES students(college_id, id),
    UNIQUE (college_id, id),
    UNIQUE (college_id, exam_id, student_id)
);

CREATE TABLE exam_marks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    exam_subject_id UUID NOT NULL,
    exam_registration_id UUID NOT NULL,
    marks_obtained NUMERIC(7,2) NOT NULL CHECK (marks_obtained >= 0),
    entered_by UUID REFERENCES users(id),
    entered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    verified_by UUID REFERENCES users(id),
    verified_at TIMESTAMPTZ,
    FOREIGN KEY (college_id, exam_subject_id) REFERENCES exam_subjects(college_id, id),
    FOREIGN KEY (college_id, exam_registration_id) REFERENCES exam_registrations(college_id, id),
    UNIQUE (college_id, exam_subject_id, exam_registration_id)
);

CREATE TABLE exam_results (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID NOT NULL,
    exam_registration_id UUID NOT NULL,
    total_marks NUMERIC(9,2) NOT NULL DEFAULT 0,
    obtained_marks NUMERIC(9,2) NOT NULL DEFAULT 0,
    percentage NUMERIC(5,2),
    grade VARCHAR(10),
    result_status VARCHAR(20) NOT NULL DEFAULT 'pending'
        CHECK (result_status IN ('pending','pass','fail','withheld')),
    published_at TIMESTAMPTZ,
    FOREIGN KEY (college_id, exam_registration_id)
        REFERENCES exam_registrations(college_id, id),
    UNIQUE (college_id, exam_registration_id),
    CHECK (obtained_marks <= total_marks OR total_marks = 0)
);

-- ---------------------------------------------------------------------------
-- 10. COLLEGE SETTINGS / NOTIFICATIONS / AUDIT
-- ---------------------------------------------------------------------------

CREATE TABLE college_settings (
    college_id UUID PRIMARY KEY REFERENCES colleges(id),
    settings JSONB NOT NULL DEFAULT '{}'::jsonb,
    updated_by UUID REFERENCES users(id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    college_id UUID REFERENCES colleges(id),
    user_id UUID NOT NULL REFERENCES users(id),
    title VARCHAR(180) NOT NULL,
    body TEXT NOT NULL,
    category VARCHAR(50),
    read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_notifications_user_unread
    ON notifications(user_id, created_at DESC) WHERE read_at IS NULL;

CREATE TABLE audit_logs (
    id BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    actor_user_id UUID REFERENCES users(id),
    college_id UUID REFERENCES colleges(id),
    university_id UUID REFERENCES universities(id),
    action VARCHAR(100) NOT NULL,
    entity_type VARCHAR(100) NOT NULL,
    entity_id UUID,
    ip_address INET,
    user_agent TEXT,
    old_values JSONB,
    new_values JSONB,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_audit_logs_college_time
    ON audit_logs(college_id, created_at DESC);
CREATE INDEX idx_audit_logs_actor_time
    ON audit_logs(actor_user_id, created_at DESC);

-- ---------------------------------------------------------------------------
-- 11. COMMON INDEXES
-- ---------------------------------------------------------------------------

CREATE INDEX idx_affiliations_university
    ON college_affiliations(university_id, status);
CREATE INDEX idx_college_users_college_role
    ON college_users(college_id, role_id, status);
CREATE INDEX idx_university_users_user
    ON university_users(user_id, status);
CREATE INDEX idx_university_access_user_college
    ON university_college_access(university_user_id, college_id, status);
CREATE INDEX idx_courses_department
    ON courses(college_id, department_id);
CREATE INDEX idx_admissions_status
    ON admission_applications(college_id, status, created_at DESC);
CREATE INDEX idx_exam_results_status
    ON exam_results(college_id, result_status);

-- ---------------------------------------------------------------------------
-- 12. RLS CONTEXT HELPERS
-- ---------------------------------------------------------------------------

CREATE SCHEMA IF NOT EXISTS app;

CREATE OR REPLACE FUNCTION app.current_user_id()
RETURNS UUID
LANGUAGE sql STABLE
AS $$
    SELECT NULLIF(current_setting('app.user_id', true), '')::uuid
$$;

CREATE OR REPLACE FUNCTION app.current_college_id()
RETURNS UUID
LANGUAGE sql STABLE
AS $$
    SELECT NULLIF(current_setting('app.college_id', true), '')::uuid
$$;

CREATE OR REPLACE FUNCTION app.is_platform_admin()
RETURNS BOOLEAN
LANGUAGE sql STABLE
AS $$
    SELECT COALESCE(NULLIF(current_setting('app.is_platform_admin', true), '')::boolean, false)
$$;

-- SECURITY DEFINER helper: checks a persisted, active university membership
-- and explicit college grant. Keep this function owned by a tightly controlled
-- schema-owner role; do not grant app-role direct write access to grant tables.
CREATE OR REPLACE FUNCTION app.university_can_access(
    target_college UUID,
    access_area TEXT DEFAULT 'academics'
)
RETURNS BOOLEAN
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM university_users uu
        JOIN university_college_access uca
          ON uca.university_user_id = uu.id
         AND uca.university_id = uu.university_id
        WHERE uu.user_id = app.current_user_id()
          AND uu.status = 'active'
          AND uca.college_id = target_college
          AND uca.status = 'active'
          AND CASE access_area
              WHEN 'students' THEN uca.can_view_students
              WHEN 'finance' THEN uca.can_view_finance
              WHEN 'examinations' THEN uca.can_view_examinations
              ELSE uca.can_view_academics
          END
    )
$$;

-- ---------------------------------------------------------------------------
-- 13. ENABLE RLS ON COLLEGE-OWNED TABLES
-- ---------------------------------------------------------------------------

DO $$
DECLARE
    t TEXT;
    tenant_tables TEXT[] := ARRAY[
        'college_users',
        'academic_sessions','departments','courses','branches','semesters','subjects',
        'students','student_guardians','student_documents','student_enrollments',
        'faculty','faculty_departments','faculty_documents',
        'admission_applications','admission_documents','admission_status_history',
        'attendance_sessions','attendance_records',
        'fee_structures','fee_structure_items','fee_invoices','fee_invoice_items',
        'fee_payments','fee_payment_allocations','payment_gateway_accounts',
        'payment_gateway_transactions','payment_gateway_webhook_events','fee_refunds',
        'exams','exam_subjects','exam_registrations','exam_marks','exam_results',
        'college_settings'
    ];
BEGIN
    FOREACH t IN ARRAY tenant_tables LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
        EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);

        -- Tenant CRUD is allowed only when the request context matches.
        -- University grants are intentionally SELECT-only, applied below.
        EXECUTE format(
            'CREATE POLICY tenant_isolation ON public.%I
             USING (app.is_platform_admin() OR college_id = app.current_college_id())
             WITH CHECK (app.is_platform_admin() OR college_id = app.current_college_id())',
            t
        );

        EXECUTE format(
            'CREATE POLICY university_read_access ON public.%I
             FOR SELECT USING (app.university_can_access(college_id, %L))',
            t,
            CASE
                WHEN t IN ('students','student_guardians','student_documents',
                           'student_enrollments','admission_applications',
                           'admission_documents','admission_status_history',
                           'attendance_sessions','attendance_records') THEN 'students'
                WHEN t IN ('fee_structures','fee_structure_items','fee_invoices',
                           'fee_invoice_items','fee_payments','fee_payment_allocations',
                           'payment_gateway_accounts','payment_gateway_transactions',
                           'payment_gateway_webhook_events','fee_refunds') THEN 'finance'
                WHEN t IN ('exams','exam_subjects','exam_registrations',
                           'exam_marks','exam_results') THEN 'examinations'
                ELSE 'academics'
            END
        );
    END LOOP;
END $$;

-- Notifications are visible to their recipient; college context also applies.
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications FORCE ROW LEVEL SECURITY;
CREATE POLICY notification_owner_read ON notifications
    FOR SELECT USING (
        user_id = app.current_user_id()
        AND (college_id IS NULL OR college_id = app.current_college_id()
             OR app.is_platform_admin())
    );
CREATE POLICY notification_owner_update ON notifications
    FOR UPDATE USING (user_id = app.current_user_id())
    WITH CHECK (user_id = app.current_user_id());

-- Audit log read policy; insertion should be performed by trusted API code.
ALTER TABLE audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_logs FORCE ROW LEVEL SECURITY;
CREATE POLICY audit_log_tenant_read ON audit_logs
    FOR SELECT USING (
        app.is_platform_admin()
        OR (college_id IS NOT NULL AND college_id = app.current_college_id())
        OR (college_id IS NOT NULL AND app.university_can_access(college_id, 'academics'))
    );

COMMIT;

-- ---------------------------------------------------------------------------
-- DEPLOYMENT / IMPLEMENTATION CHECKLIST
-- ---------------------------------------------------------------------------
-- A. Student portal identity is linked through students.user_id. If student
--    users also need college_users rows, create them in the same transaction
--    and retain the one-college-per-user UNIQUE constraint on college_users.
--
-- B. The app role must not own tables, be superuser, or have BYPASSRLS.
--    Grant only required SELECT/INSERT/UPDATE/DELETE privileges.
--
-- C. Set request context INSIDE EACH TRANSACTION:
--    SELECT set_config('app.user_id', $1, true);
--    SELECT set_config('app.college_id', $2, true); -- college request
--    SELECT set_config('app.is_platform_admin', $3, true);
--    Use a separate university context/authorization check for university APIs.
--
-- D. University access policies above are read-only at RLS level. Add narrow,
--    explicit write policies only if a real university workflow requires them.
--
-- E. Validate payment webhook signatures in Go before marking any payment
--    successful. Use provider event IDs for idempotency. Never store raw secrets
--    in JSONB; encrypted_credentials must be encrypted outside PostgreSQL or
--    use a managed secret store, with only references stored here.
--
-- F. Add updated_at triggers, retention policies, backups, migration tooling,
--    and production role grants before deployment.
