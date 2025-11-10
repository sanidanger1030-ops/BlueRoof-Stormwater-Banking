;; Asset Registry Contract
;; Registers rooftop detention systems with design specifications and owner details

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-params (err u104))

;; Data Variables
(define-data-var asset-id-nonce uint u0)
(define-data-var total-registered-assets uint u0)
(define-data-var registration-fee uint u1000000) ;; 1 STX in microSTX

;; Data Maps
(define-map assets
    { asset-id: uint }
    {
        owner: principal,
        property-address: (string-ascii 256),
        roof-area: uint,
        storage-capacity: uint,
        substrate-depth: uint,
        outlet-diameter: uint,
        drainage-coefficient: uint,
        design-detention-volume: uint,
        installation-date: uint,
        active: bool,
        verified: bool
    }
)

(define-map owner-assets
    { owner: principal }
    { asset-ids: (list 50 uint) }
)

(define-map asset-maintenance-records
    { asset-id: uint, record-id: uint }
    {
        maintenance-date: uint,
        maintenance-type: (string-ascii 64),
        inspector: principal,
        notes: (string-ascii 512)
    }
)

(define-map asset-record-count
    { asset-id: uint }
    { count: uint }
)

;; Authorization map for operators
(define-map authorized-operators
    { operator: principal }
    { authorized: bool }
)

;; Public Functions

;; Register a new rooftop detention asset
(define-public (register-asset 
    (property-address (string-ascii 256))
    (roof-area uint)
    (storage-capacity uint)
    (substrate-depth uint)
    (outlet-diameter uint)
    (drainage-coefficient uint)
    (design-detention-volume uint)
    (installation-date uint))
    (let
        (
            (new-asset-id (+ (var-get asset-id-nonce) u1))
            (caller tx-sender)
        )
        ;; Validate parameters
        (asserts! (> roof-area u0) err-invalid-params)
        (asserts! (> storage-capacity u0) err-invalid-params)
        (asserts! (> design-detention-volume u0) err-invalid-params)
        
        ;; Store asset data
        (map-set assets
            { asset-id: new-asset-id }
            {
                owner: caller,
                property-address: property-address,
                roof-area: roof-area,
                storage-capacity: storage-capacity,
                substrate-depth: substrate-depth,
                outlet-diameter: outlet-diameter,
                drainage-coefficient: drainage-coefficient,
                design-detention-volume: design-detention-volume,
                installation-date: installation-date,
                active: true,
                verified: false
            }
        )
        
        ;; Update owner's asset list
        (match (map-get? owner-assets { owner: caller })
            owner-data
            (map-set owner-assets
                { owner: caller }
                { asset-ids: (unwrap! (as-max-len? (append (get asset-ids owner-data) new-asset-id) u50) err-invalid-params) }
            )
            (map-set owner-assets
                { owner: caller }
                { asset-ids: (list new-asset-id) }
            )
        )
        
        ;; Initialize maintenance record count
        (map-set asset-record-count
            { asset-id: new-asset-id }
            { count: u0 }
        )
        
        ;; Update counters
        (var-set asset-id-nonce new-asset-id)
        (var-set total-registered-assets (+ (var-get total-registered-assets) u1))
        
        (ok new-asset-id)
    )
)

;; Update asset status (active/inactive)
(define-public (update-asset-status (asset-id uint) (active bool))
    (let
        (
            (asset-data (unwrap! (map-get? assets { asset-id: asset-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner asset-data)) err-unauthorized)
        
        (map-set assets
            { asset-id: asset-id }
            (merge asset-data { active: active })
        )
        
        (ok true)
    )
)

;; Verify asset (only authorized operators)
(define-public (verify-asset (asset-id uint))
    (let
        (
            (asset-data (unwrap! (map-get? assets { asset-id: asset-id }) err-not-found))
        )
        (asserts! (is-authorized-operator tx-sender) err-unauthorized)
        
        (map-set assets
            { asset-id: asset-id }
            (merge asset-data { verified: true })
        )
        
        (ok true)
    )
)

;; Add maintenance record for an asset
(define-public (add-maintenance-record
    (asset-id uint)
    (maintenance-type (string-ascii 64))
    (notes (string-ascii 512)))
    (let
        (
            (asset-data (unwrap! (map-get? assets { asset-id: asset-id }) err-not-found))
            (record-count-data (unwrap! (map-get? asset-record-count { asset-id: asset-id }) err-not-found))
            (new-record-id (+ (get count record-count-data) u1))
        )
        (asserts! (or 
            (is-eq tx-sender (get owner asset-data))
            (is-authorized-operator tx-sender)
        ) err-unauthorized)
        
        (map-set asset-maintenance-records
            { asset-id: asset-id, record-id: new-record-id }
            {
                maintenance-date: stacks-block-height,
                maintenance-type: maintenance-type,
                inspector: tx-sender,
                notes: notes
            }
        )
        
        (map-set asset-record-count
            { asset-id: asset-id }
            { count: new-record-id }
        )
        
        (ok new-record-id)
    )
)

;; Transfer asset ownership
(define-public (transfer-asset (asset-id uint) (new-owner principal))
    (let
        (
            (asset-data (unwrap! (map-get? assets { asset-id: asset-id }) err-not-found))
            (old-owner (get owner asset-data))
        )
        (asserts! (is-eq tx-sender old-owner) err-unauthorized)
        (asserts! (not (is-eq old-owner new-owner)) err-invalid-params)
        
        (map-set assets
            { asset-id: asset-id }
            (merge asset-data { owner: new-owner })
        )
        
        (ok true)
    )
)

;; Admin function to authorize operators
(define-public (authorize-operator (operator principal) (authorized bool))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-operators { operator: operator } { authorized: authorized }))
    )
)

;; Read Only Functions

(define-read-only (get-asset (asset-id uint))
    (ok (map-get? assets { asset-id: asset-id }))
)

(define-read-only (get-owner-assets (owner principal))
    (ok (map-get? owner-assets { owner: owner }))
)

(define-read-only (get-maintenance-record (asset-id uint) (record-id uint))
    (ok (map-get? asset-maintenance-records { asset-id: asset-id, record-id: record-id }))
)

(define-read-only (get-maintenance-record-count (asset-id uint))
    (ok (map-get? asset-record-count { asset-id: asset-id }))
)

(define-read-only (get-total-assets)
    (ok (var-get total-registered-assets))
)

(define-read-only (is-authorized-operator (operator principal))
    (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

(define-read-only (is-asset-verified (asset-id uint))
    (match (map-get? assets { asset-id: asset-id })
        asset-data (ok (get verified asset-data))
        err-not-found
    )
)

(define-read-only (is-asset-active (asset-id uint))
    (match (map-get? assets { asset-id: asset-id })
        asset-data (ok (get active asset-data))
        err-not-found
    )
)

