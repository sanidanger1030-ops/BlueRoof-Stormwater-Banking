;; Rainfall Oracle Contract
;; Ingests and stores precipitation data from trusted sources

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-invalid-params (err u203))
(define-constant err-already-exists (err u204))

;; Data Variables
(define-data-var storm-event-nonce uint u0)
(define-data-var total-storm-events uint u0)
(define-data-var min-rainfall-threshold uint u5) ;; Minimum 0.05 inches (5 hundredths)

;; Data Maps
(define-map storm-events
    { event-id: uint }
    {
        location-id: (string-ascii 128),
        start-block: uint,
        end-block: uint,
        total-rainfall: uint,
        peak-intensity: uint,
        duration-minutes: uint,
        data-source: (string-ascii 64),
        reporter: principal,
        verified: bool,
        timestamp: uint
    }
)

(define-map rainfall-readings
    { event-id: uint, reading-id: uint }
    {
        block-height: uint,
        intensity: uint,
        cumulative-depth: uint,
        timestamp: uint
    }
)

(define-map event-reading-count
    { event-id: uint }
    { count: uint }
)

(define-map location-events
    { location-id: (string-ascii 128) }
    { event-ids: (list 100 uint) }
)

;; Trusted data sources
(define-map authorized-reporters
    { reporter: principal }
    { authorized: bool, source-name: (string-ascii 64) }
)

(define-map gauge-locations
    { location-id: (string-ascii 128) }
    {
        latitude: int,
        longitude: int,
        elevation: uint,
        gauge-type: (string-ascii 32),
        active: bool
    }
)

;; Public Functions

;; Register a new storm event
(define-public (register-storm-event
    (location-id (string-ascii 128))
    (start-block uint)
    (end-block uint)
    (total-rainfall uint)
    (peak-intensity uint)
    (duration-minutes uint)
    (data-source (string-ascii 64)))
    (let
        (
            (new-event-id (+ (var-get storm-event-nonce) u1))
            (caller tx-sender)
        )
        ;; Validate caller is authorized
        (asserts! (is-authorized-reporter caller) err-unauthorized)
        
        ;; Validate parameters
        (asserts! (>= total-rainfall (var-get min-rainfall-threshold)) err-invalid-params)
        (asserts! (> end-block start-block) err-invalid-params)
        (asserts! (> duration-minutes u0) err-invalid-params)
        
        ;; Store storm event
        (map-set storm-events
            { event-id: new-event-id }
            {
                location-id: location-id,
                start-block: start-block,
                end-block: end-block,
                total-rainfall: total-rainfall,
                peak-intensity: peak-intensity,
                duration-minutes: duration-minutes,
                data-source: data-source,
                reporter: caller,
                verified: true,
                timestamp: stacks-block-height
            }
        )
        
        ;; Initialize reading count
        (map-set event-reading-count
            { event-id: new-event-id }
            { count: u0 }
        )
        
        ;; Update location events
        (match (map-get? location-events { location-id: location-id })
            location-data
            (map-set location-events
                { location-id: location-id }
                { event-ids: (unwrap! (as-max-len? (append (get event-ids location-data) new-event-id) u100) err-invalid-params) }
            )
            (map-set location-events
                { location-id: location-id }
                { event-ids: (list new-event-id) }
            )
        )
        
        ;; Update counters
        (var-set storm-event-nonce new-event-id)
        (var-set total-storm-events (+ (var-get total-storm-events) u1))
        
        (ok new-event-id)
    )
)

;; Add rainfall reading to an event
(define-public (add-rainfall-reading
    (event-id uint)
    (intensity uint)
    (cumulative-depth uint))
    (let
        (
            (event-data (unwrap! (map-get? storm-events { event-id: event-id }) err-not-found))
            (reading-count-data (unwrap! (map-get? event-reading-count { event-id: event-id }) err-not-found))
            (new-reading-id (+ (get count reading-count-data) u1))
        )
        ;; Validate caller is authorized
        (asserts! (is-authorized-reporter tx-sender) err-unauthorized)
        
        ;; Store reading
        (map-set rainfall-readings
            { event-id: event-id, reading-id: new-reading-id }
            {
                block-height: stacks-block-height,
                intensity: intensity,
                cumulative-depth: cumulative-depth,
                timestamp: stacks-block-height
            }
        )
        
        ;; Update reading count
        (map-set event-reading-count
            { event-id: event-id }
            { count: new-reading-id }
        )
        
        (ok new-reading-id)
    )
)

;; Register a gauge location
(define-public (register-gauge-location
    (location-id (string-ascii 128))
    (latitude int)
    (longitude int)
    (elevation uint)
    (gauge-type (string-ascii 32)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (ok (map-set gauge-locations
            { location-id: location-id }
            {
                latitude: latitude,
                longitude: longitude,
                elevation: elevation,
                gauge-type: gauge-type,
                active: true
            }
        ))
    )
)

;; Update gauge location status
(define-public (update-gauge-status (location-id (string-ascii 128)) (active bool))
    (let
        (
            (gauge-data (unwrap! (map-get? gauge-locations { location-id: location-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (ok (map-set gauge-locations
            { location-id: location-id }
            (merge gauge-data { active: active })
        ))
    )
)

;; Authorize a data reporter
(define-public (authorize-reporter (reporter principal) (authorized bool) (source-name (string-ascii 64)))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-reporters 
            { reporter: reporter } 
            { authorized: authorized, source-name: source-name }
        ))
    )
)

;; Update minimum rainfall threshold
(define-public (update-min-threshold (new-threshold uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set min-rainfall-threshold new-threshold)
        (ok true)
    )
)

;; Read Only Functions

(define-read-only (get-storm-event (event-id uint))
    (ok (map-get? storm-events { event-id: event-id }))
)

(define-read-only (get-rainfall-reading (event-id uint) (reading-id uint))
    (ok (map-get? rainfall-readings { event-id: event-id, reading-id: reading-id }))
)

(define-read-only (get-reading-count (event-id uint))
    (ok (map-get? event-reading-count { event-id: event-id }))
)

(define-read-only (get-location-events (location-id (string-ascii 128)))
    (ok (map-get? location-events { location-id: location-id }))
)

(define-read-only (get-gauge-location (location-id (string-ascii 128)))
    (ok (map-get? gauge-locations { location-id: location-id }))
)

(define-read-only (get-total-events)
    (ok (var-get total-storm-events))
)

(define-read-only (get-min-threshold)
    (ok (var-get min-rainfall-threshold))
)

(define-read-only (is-authorized-reporter (reporter principal))
    (default-to false (get authorized (map-get? authorized-reporters { reporter: reporter })))
)

(define-read-only (get-reporter-info (reporter principal))
    (ok (map-get? authorized-reporters { reporter: reporter }))
)

