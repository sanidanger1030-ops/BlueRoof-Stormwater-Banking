;; Detention Metrics Contract
;; Computes and records stormwater detention performance metrics

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-not-found (err u301))
(define-constant err-unauthorized (err u302))
(define-constant err-invalid-params (err u303))
(define-constant err-calculation-error (err u304))

;; Data Variables
(define-data-var performance-record-nonce uint u0)
(define-data-var total-performance-records uint u0)
(define-data-var min-performance-score uint u50) ;; Minimum 50% of design target

;; Data Maps
(define-map performance-records
    { record-id: uint }
    {
        asset-id: uint,
        event-id: uint,
        peak-flow-reduction: uint,
        time-to-peak-delay: uint,
        volume-detained: uint,
        volume-released: uint,
        performance-score: uint,
        meets-design-target: bool,
        calculation-block: uint,
        calculator: principal,
        verified: bool
    }
)

(define-map asset-performance-history
    { asset-id: uint }
    { record-ids: (list 100 uint) }
)

(define-map event-asset-performance
    { event-id: uint, asset-id: uint }
    { record-id: uint }
)

(define-map performance-metrics-detail
    { record-id: uint }
    {
        pre-development-peak: uint,
        post-development-peak: uint,
        design-peak: uint,
        actual-peak: uint,
        pre-development-time: uint,
        post-development-time: uint,
        rainfall-depth: uint
    }
)

;; Authorized calculators (can be automated oracles or verified operators)
(define-map authorized-calculators
    { calculator: principal }
    { authorized: bool }
)

;; Public Functions

;; Record performance metrics for an asset during a storm event
(define-public (record-performance
    (asset-id uint)
    (event-id uint)
    (peak-flow-reduction uint)
    (time-to-peak-delay uint)
    (volume-detained uint)
    (volume-released uint)
    (performance-score uint)
    (meets-design-target bool))
    (let
        (
            (new-record-id (+ (var-get performance-record-nonce) u1))
            (caller tx-sender)
        )
        ;; Validate caller is authorized
        (asserts! (is-authorized-calculator caller) err-unauthorized)
        
        ;; Validate parameters
        (asserts! (<= peak-flow-reduction u100) err-invalid-params)
        (asserts! (> volume-detained u0) err-invalid-params)
        (asserts! (<= performance-score u100) err-invalid-params)
        
        ;; Check if record already exists for this asset-event pair
        (asserts! (is-none (map-get? event-asset-performance { event-id: event-id, asset-id: asset-id })) err-invalid-params)
        
        ;; Store performance record
        (map-set performance-records
            { record-id: new-record-id }
            {
                asset-id: asset-id,
                event-id: event-id,
                peak-flow-reduction: peak-flow-reduction,
                time-to-peak-delay: time-to-peak-delay,
                volume-detained: volume-detained,
                volume-released: volume-released,
                performance-score: performance-score,
                meets-design-target: meets-design-target,
                calculation-block: stacks-block-height,
                calculator: caller,
                verified: true
            }
        )
        
        ;; Link event and asset to this record
        (map-set event-asset-performance
            { event-id: event-id, asset-id: asset-id }
            { record-id: new-record-id }
        )
        
        ;; Update asset performance history
        (match (map-get? asset-performance-history { asset-id: asset-id })
            history-data
            (map-set asset-performance-history
                { asset-id: asset-id }
                { record-ids: (unwrap! (as-max-len? (append (get record-ids history-data) new-record-id) u100) err-invalid-params) }
            )
            (map-set asset-performance-history
                { asset-id: asset-id }
                { record-ids: (list new-record-id) }
            )
        )
        
        ;; Update counters
        (var-set performance-record-nonce new-record-id)
        (var-set total-performance-records (+ (var-get total-performance-records) u1))
        
        (ok new-record-id)
    )
)

;; Add detailed metrics to a performance record
(define-public (add-performance-detail
    (record-id uint)
    (pre-development-peak uint)
    (post-development-peak uint)
    (design-peak uint)
    (actual-peak uint)
    (pre-development-time uint)
    (post-development-time uint)
    (rainfall-depth uint))
    (let
        (
            (record-data (unwrap! (map-get? performance-records { record-id: record-id }) err-not-found))
        )
        ;; Validate caller is authorized
        (asserts! (is-authorized-calculator tx-sender) err-unauthorized)
        
        ;; Store detailed metrics
        (ok (map-set performance-metrics-detail
            { record-id: record-id }
            {
                pre-development-peak: pre-development-peak,
                post-development-peak: post-development-peak,
                design-peak: design-peak,
                actual-peak: actual-peak,
                pre-development-time: pre-development-time,
                post-development-time: post-development-time,
                rainfall-depth: rainfall-depth
            }
        ))
    )
)

;; Calculate performance score (simplified calculation)
(define-public (calculate-and-record-performance
    (asset-id uint)
    (event-id uint)
    (volume-detained uint)
    (design-volume uint)
    (peak-reduction uint)
    (time-delay uint))
    (let
        (
            (volume-ratio (/ (* volume-detained u100) design-volume))
            (performance-score (/ (+ volume-ratio peak-reduction) u2))
            (meets-target (>= performance-score (var-get min-performance-score)))
        )
        ;; Validate caller
        (asserts! (is-authorized-calculator tx-sender) err-unauthorized)
        (asserts! (> design-volume u0) err-calculation-error)
        
        ;; Record the performance
        (record-performance
            asset-id
            event-id
            peak-reduction
            time-delay
            volume-detained
            u0 ;; volume-released (simplified)
            performance-score
            meets-target
        )
    )
)

;; Authorize a calculator
(define-public (authorize-calculator (calculator principal) (authorized bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-calculators { calculator: calculator } { authorized: authorized }))
    )
)

;; Update minimum performance score
(define-public (update-min-performance-score (new-score uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-score u100) err-invalid-params)
        (var-set min-performance-score new-score)
        (ok true)
    )
)

;; Read Only Functions

(define-read-only (get-performance-record (record-id uint))
    (ok (map-get? performance-records { record-id: record-id }))
)

(define-read-only (get-performance-detail (record-id uint))
    (ok (map-get? performance-metrics-detail { record-id: record-id }))
)

(define-read-only (get-asset-performance-history (asset-id uint))
    (ok (map-get? asset-performance-history { asset-id: asset-id }))
)

(define-read-only (get-event-asset-performance (event-id uint) (asset-id uint))
    (ok (map-get? event-asset-performance { event-id: event-id, asset-id: asset-id }))
)

(define-read-only (get-total-records)
    (ok (var-get total-performance-records))
)

(define-read-only (get-min-performance-score)
    (ok (var-get min-performance-score))
)

(define-read-only (is-authorized-calculator (calculator principal))
    (default-to false (get authorized (map-get? authorized-calculators { calculator: calculator })))
)

(define-read-only (calculate-average-performance (asset-id uint) (record-count uint))
    (let
        (
            (history (unwrap! (map-get? asset-performance-history { asset-id: asset-id }) err-not-found))
            (total-records (len (get record-ids history)))
        )
        (if (is-eq total-records u0)
            (ok u0)
            (ok u0) ;; Simplified - would need iteration logic
        )
    )
)

