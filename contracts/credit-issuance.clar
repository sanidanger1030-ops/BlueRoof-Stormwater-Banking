;; Credit Issuance Contract
;; Mints and manages stormwater retention credits based on verified performance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u400))
(define-constant err-not-found (err u401))
(define-constant err-unauthorized (err u402))
(define-constant err-invalid-params (err u403))
(define-constant err-insufficient-balance (err u404))
(define-constant err-transfer-failed (err u405))

;; Data Variables
(define-data-var total-credits-issued uint u0)
(define-data-var total-credits-retired uint u0)
(define-data-var credit-price uint u100000) ;; Base price per credit in microSTX
(define-data-var credits-per-gallon uint u1) ;; Credits issued per 1000 gallons detained

;; Data Maps
(define-map credit-balances
    { owner: principal }
    { balance: uint }
)

(define-map credit-issuance-records
    { issuance-id: uint }
    {
        recipient: principal,
        asset-id: uint,
        performance-record-id: uint,
        credits-issued: uint,
        issuance-block: uint,
        volume-basis: uint,
        performance-multiplier: uint
    }
)

(define-map credit-transfers
    { transfer-id: uint }
    {
        from: principal,
        to: principal,
        amount: uint,
        transfer-block: uint,
        transfer-price: uint
    }
)

(define-map credit-retirements
    { retirement-id: uint }
    {
        owner: principal,
        credits-retired: uint,
        retirement-block: uint,
        reason: (string-ascii 256)
    }
)

(define-map asset-total-credits
    { asset-id: uint }
    { total-credits: uint }
)

;; Nonces
(define-data-var issuance-nonce uint u0)
(define-data-var transfer-nonce uint u0)
(define-data-var retirement-nonce uint u0)

;; Authorized minters (typically the detention-metrics contract or verified operators)
(define-map authorized-minters
    { minter: principal }
    { authorized: bool }
)

;; Public Functions

;; Issue credits based on verified performance
(define-public (issue-credits
    (recipient principal)
    (asset-id uint)
    (performance-record-id uint)
    (volume-detained uint)
    (performance-score uint))
    (let
        (
            (performance-multiplier (/ performance-score u100))
            (base-credits (/ volume-detained u1000))
            (credits-to-issue (* base-credits (var-get credits-per-gallon)))
            (new-issuance-id (+ (var-get issuance-nonce) u1))
            (current-balance (default-to u0 (get balance (map-get? credit-balances { owner: recipient }))))
        )
        ;; Validate caller is authorized
        (asserts! (is-authorized-minter tx-sender) err-unauthorized)
        
        ;; Validate parameters
        (asserts! (> credits-to-issue u0) err-invalid-params)
        (asserts! (> performance-score u0) err-invalid-params)
        
        ;; Record issuance
        (map-set credit-issuance-records
            { issuance-id: new-issuance-id }
            {
                recipient: recipient,
                asset-id: asset-id,
                performance-record-id: performance-record-id,
                credits-issued: credits-to-issue,
                issuance-block: stacks-block-height,
                volume-basis: volume-detained,
                performance-multiplier: performance-score
            }
        )
        
        ;; Update recipient balance
        (map-set credit-balances
            { owner: recipient }
            { balance: (+ current-balance credits-to-issue) }
        )
        
        ;; Update asset total credits
        (match (map-get? asset-total-credits { asset-id: asset-id })
            asset-credits
            (map-set asset-total-credits
                { asset-id: asset-id }
                { total-credits: (+ (get total-credits asset-credits) credits-to-issue) }
            )
            (map-set asset-total-credits
                { asset-id: asset-id }
                { total-credits: credits-to-issue }
            )
        )
        
        ;; Update global counters
        (var-set issuance-nonce new-issuance-id)
        (var-set total-credits-issued (+ (var-get total-credits-issued) credits-to-issue))
        
        (ok { issuance-id: new-issuance-id, credits-issued: credits-to-issue })
    )
)

;; Transfer credits between parties
(define-public (transfer-credits (to principal) (amount uint) (price uint))
    (let
        (
            (sender-balance (default-to u0 (get balance (map-get? credit-balances { owner: tx-sender }))))
            (recipient-balance (default-to u0 (get balance (map-get? credit-balances { owner: to }))))
            (new-transfer-id (+ (var-get transfer-nonce) u1))
        )
        ;; Validate transfer
        (asserts! (>= sender-balance amount) err-insufficient-balance)
        (asserts! (> amount u0) err-invalid-params)
        (asserts! (not (is-eq tx-sender to)) err-invalid-params)
        
        ;; Update balances
        (map-set credit-balances
            { owner: tx-sender }
            { balance: (- sender-balance amount) }
        )
        
        (map-set credit-balances
            { owner: to }
            { balance: (+ recipient-balance amount) }
        )
        
        ;; Record transfer
        (map-set credit-transfers
            { transfer-id: new-transfer-id }
            {
                from: tx-sender,
                to: to,
                amount: amount,
                transfer-block: stacks-block-height,
                transfer-price: price
            }
        )
        
        (var-set transfer-nonce new-transfer-id)
        
        (ok new-transfer-id)
    )
)

;; Retire credits (remove from circulation)
(define-public (retire-credits (amount uint) (reason (string-ascii 256)))
    (let
        (
            (owner-balance (default-to u0 (get balance (map-get? credit-balances { owner: tx-sender }))))
            (new-retirement-id (+ (var-get retirement-nonce) u1))
        )
        ;; Validate retirement
        (asserts! (>= owner-balance amount) err-insufficient-balance)
        (asserts! (> amount u0) err-invalid-params)
        
        ;; Update balance
        (map-set credit-balances
            { owner: tx-sender }
            { balance: (- owner-balance amount) }
        )
        
        ;; Record retirement
        (map-set credit-retirements
            { retirement-id: new-retirement-id }
            {
                owner: tx-sender,
                credits-retired: amount,
                retirement-block: stacks-block-height,
                reason: reason
            }
        )
        
        ;; Update global counter
        (var-set retirement-nonce new-retirement-id)
        (var-set total-credits-retired (+ (var-get total-credits-retired) amount))
        
        (ok new-retirement-id)
    )
)

;; Authorize a minter
(define-public (authorize-minter (minter principal) (authorized bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-minters { minter: minter } { authorized: authorized }))
    )
)

;; Update credit pricing parameters
(define-public (update-credit-price (new-price uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set credit-price new-price)
        (ok true)
    )
)

(define-public (update-credits-per-gallon (new-rate uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-rate u0) err-invalid-params)
        (var-set credits-per-gallon new-rate)
        (ok true)
    )
)

;; Read Only Functions

(define-read-only (get-balance (owner principal))
    (ok (default-to u0 (get balance (map-get? credit-balances { owner: owner }))))
)

(define-read-only (get-issuance-record (issuance-id uint))
    (ok (map-get? credit-issuance-records { issuance-id: issuance-id }))
)

(define-read-only (get-transfer-record (transfer-id uint))
    (ok (map-get? credit-transfers { transfer-id: transfer-id }))
)

(define-read-only (get-retirement-record (retirement-id uint))
    (ok (map-get? credit-retirements { retirement-id: retirement-id }))
)

(define-read-only (get-asset-credits (asset-id uint))
    (ok (map-get? asset-total-credits { asset-id: asset-id }))
)

(define-read-only (get-total-issued)
    (ok (var-get total-credits-issued))
)

(define-read-only (get-total-retired)
    (ok (var-get total-credits-retired))
)

(define-read-only (get-circulating-supply)
    (ok (- (var-get total-credits-issued) (var-get total-credits-retired)))
)

(define-read-only (get-credit-price)
    (ok (var-get credit-price))
)

(define-read-only (is-authorized-minter (minter principal))
    (default-to false (get authorized (map-get? authorized-minters { minter: minter })))
)

