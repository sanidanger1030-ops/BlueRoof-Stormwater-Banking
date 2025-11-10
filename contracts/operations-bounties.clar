;; Operations Bounties Contract
;; Manages rewards for maintenance, inspections, and operations activities

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u500))
(define-constant err-not-found (err u501))
(define-constant err-unauthorized (err u502))
(define-constant err-invalid-params (err u503))
(define-constant err-insufficient-funds (err u504))
(define-constant err-already-claimed (err u505))

;; Bounty types
(define-constant bounty-type-inspection u1)
(define-constant bounty-type-cleaning u2)
(define-constant bounty-type-maintenance u3)
(define-constant bounty-type-repair u4)
(define-constant bounty-type-documentation u5)

;; Data Variables
(define-data-var bounty-nonce uint u0)
(define-data-var claim-nonce uint u0)
(define-data-var total-bounties-posted uint u0)
(define-data-var total-bounties-claimed uint u0)
(define-data-var total-rewards-distributed uint u0)

;; Reward amounts (in microSTX)
(define-data-var inspection-reward uint u500000)
(define-data-var cleaning-reward uint u750000)
(define-data-var maintenance-reward uint u1000000)
(define-data-var repair-reward uint u1500000)
(define-data-var documentation-reward uint u250000)

;; Data Maps
(define-map bounties
    { bounty-id: uint }
    {
        asset-id: uint,
        bounty-type: uint,
        description: (string-ascii 256),
        reward-amount: uint,
        posted-by: principal,
        posted-block: uint,
        claimed: bool,
        claimant: (optional principal),
        claim-block: (optional uint),
        verified: bool
    }
)

(define-map bounty-claims
    { claim-id: uint }
    {
        bounty-id: uint,
        claimant: principal,
        claim-block: uint,
        evidence: (string-ascii 512),
        verified: bool,
        verified-by: (optional principal),
        reward-paid: bool
    }
)

(define-map asset-bounties
    { asset-id: uint }
    { bounty-ids: (list 50 uint) }
)

(define-map worker-claims
    { worker: principal }
    { claim-ids: (list 100 uint), total-earned: uint }
)

(define-map authorized-verifiers
    { verifier: principal }
    { authorized: bool }
)

;; Contract fund balance
(define-map contract-funds
    { key: (string-ascii 16) }
    { balance: uint }
)

;; Public Functions

;; Post a bounty for maintenance work
(define-public (post-bounty
    (asset-id uint)
    (bounty-type uint)
    (description (string-ascii 256))
    (reward-amount uint))
    (let
        (
            (new-bounty-id (+ (var-get bounty-nonce) u1))
        )
        ;; Validate bounty type
        (asserts! (and (>= bounty-type u1) (<= bounty-type u5)) err-invalid-params)
        (asserts! (> reward-amount u0) err-invalid-params)
        
        ;; Store bounty
        (map-set bounties
            { bounty-id: new-bounty-id }
            {
                asset-id: asset-id,
                bounty-type: bounty-type,
                description: description,
                reward-amount: reward-amount,
                posted-by: tx-sender,
                posted-block: stacks-block-height,
                claimed: false,
                claimant: none,
                claim-block: none,
                verified: false
            }
        )
        
        ;; Update asset bounties
        (match (map-get? asset-bounties { asset-id: asset-id })
            asset-data
            (map-set asset-bounties
                { asset-id: asset-id }
                { bounty-ids: (unwrap! (as-max-len? (append (get bounty-ids asset-data) new-bounty-id) u50) err-invalid-params) }
            )
            (map-set asset-bounties
                { asset-id: asset-id }
                { bounty-ids: (list new-bounty-id) }
            )
        )
        
        ;; Update counters
        (var-set bounty-nonce new-bounty-id)
        (var-set total-bounties-posted (+ (var-get total-bounties-posted) u1))
        
        (ok new-bounty-id)
    )
)

;; Claim a bounty by submitting evidence
(define-public (claim-bounty
    (bounty-id uint)
    (evidence (string-ascii 512)))
    (let
        (
            (bounty-data (unwrap! (map-get? bounties { bounty-id: bounty-id }) err-not-found))
            (new-claim-id (+ (var-get claim-nonce) u1))
        )
        ;; Validate bounty is not already claimed
        (asserts! (not (get claimed bounty-data)) err-already-claimed)
        
        ;; Store claim
        (map-set bounty-claims
            { claim-id: new-claim-id }
            {
                bounty-id: bounty-id,
                claimant: tx-sender,
                claim-block: stacks-block-height,
                evidence: evidence,
                verified: false,
                verified-by: none,
                reward-paid: false
            }
        )
        
        ;; Update bounty status
        (map-set bounties
            { bounty-id: bounty-id }
            (merge bounty-data {
                claimed: true,
                claimant: (some tx-sender),
                claim-block: (some stacks-block-height)
            })
        )
        
        ;; Update worker claims
        (match (map-get? worker-claims { worker: tx-sender })
            worker-data
            (map-set worker-claims
                { worker: tx-sender }
                {
                    claim-ids: (unwrap! (as-max-len? (append (get claim-ids worker-data) new-claim-id) u100) err-invalid-params),
                    total-earned: (get total-earned worker-data)
                }
            )
            (map-set worker-claims
                { worker: tx-sender }
                { claim-ids: (list new-claim-id), total-earned: u0 }
            )
        )
        
        ;; Update counters
        (var-set claim-nonce new-claim-id)
        (var-set total-bounties-claimed (+ (var-get total-bounties-claimed) u1))
        
        (ok new-claim-id)
    )
)

;; Verify a bounty claim and release payment
(define-public (verify-and-pay-claim (claim-id uint) (approved bool))
    (let
        (
            (claim-data (unwrap! (map-get? bounty-claims { claim-id: claim-id }) err-not-found))
            (bounty-data (unwrap! (map-get? bounties { bounty-id: (get bounty-id claim-data) }) err-not-found))
            (worker-data (unwrap! (map-get? worker-claims { worker: (get claimant claim-data) }) err-not-found))
        )
        ;; Validate verifier is authorized
        (asserts! (is-authorized-verifier tx-sender) err-unauthorized)
        (asserts! (not (get reward-paid claim-data)) err-already-claimed)
        
        ;; Update claim verification
        (map-set bounty-claims
            { claim-id: claim-id }
            (merge claim-data {
                verified: approved,
                verified-by: (some tx-sender),
                reward-paid: approved
            })
        )
        
        ;; Update bounty verification
        (map-set bounties
            { bounty-id: (get bounty-id claim-data) }
            (merge bounty-data { verified: approved })
        )
        
        ;; Update worker total earnings if approved
        (if approved
            (begin
                (map-set worker-claims
                    { worker: (get claimant claim-data) }
                    (merge worker-data {
                        total-earned: (+ (get total-earned worker-data) (get reward-amount bounty-data))
                    })
                )
                (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) (get reward-amount bounty-data)))
            )
            true
        )
        
        (ok approved)
    )
)

;; Authorize a verifier
(define-public (authorize-verifier (verifier principal) (authorized bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-verifiers { verifier: verifier } { authorized: authorized }))
    )
)

;; Update reward amounts
(define-public (update-reward-amount (bounty-type uint) (new-amount uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (> new-amount u0) err-invalid-params)
        
        (if (is-eq bounty-type bounty-type-inspection)
            (var-set inspection-reward new-amount)
            (if (is-eq bounty-type bounty-type-cleaning)
                (var-set cleaning-reward new-amount)
                (if (is-eq bounty-type bounty-type-maintenance)
                    (var-set maintenance-reward new-amount)
                    (if (is-eq bounty-type bounty-type-repair)
                        (var-set repair-reward new-amount)
                        (var-set documentation-reward new-amount)
                    )
                )
            )
        )
        
        (ok true)
    )
)

;; Read Only Functions

(define-read-only (get-bounty (bounty-id uint))
    (ok (map-get? bounties { bounty-id: bounty-id }))
)

(define-read-only (get-claim (claim-id uint))
    (ok (map-get? bounty-claims { claim-id: claim-id }))
)

(define-read-only (get-asset-bounties (asset-id uint))
    (ok (map-get? asset-bounties { asset-id: asset-id }))
)

(define-read-only (get-worker-claims (worker principal))
    (ok (map-get? worker-claims { worker: worker }))
)

(define-read-only (get-total-bounties)
    (ok (var-get total-bounties-posted))
)

(define-read-only (get-total-claimed)
    (ok (var-get total-bounties-claimed))
)

(define-read-only (get-total-rewards-distributed)
    (ok (var-get total-rewards-distributed))
)

(define-read-only (get-reward-amount (bounty-type uint))
    (ok 
        (if (is-eq bounty-type bounty-type-inspection)
            (var-get inspection-reward)
            (if (is-eq bounty-type bounty-type-cleaning)
                (var-get cleaning-reward)
                (if (is-eq bounty-type bounty-type-maintenance)
                    (var-get maintenance-reward)
                    (if (is-eq bounty-type bounty-type-repair)
                        (var-get repair-reward)
                        (var-get documentation-reward)
                    )
                )
            )
        )
    )
)

(define-read-only (is-authorized-verifier (verifier principal))
    (default-to false (get authorized (map-get? authorized-verifiers { verifier: verifier })))
)

