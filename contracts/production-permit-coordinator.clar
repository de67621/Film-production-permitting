;; Production Permit Coordinator
;; Manages filming permits, location access, crew notifications, and compliance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-invalid-params (err u105))
(define-constant err-permit-not-approved (err u106))
(define-constant err-already-notified (err u107))
(define-constant err-crew-exists (err u108))

;; Data Variables
(define-data-var permit-nonce uint u0)
(define-data-var location-nonce uint u0)
(define-data-var notification-nonce uint u0)
(define-data-var crew-nonce uint u0)

;; Data Maps
(define-map permits
    uint
    {
        applicant: principal,
        production-name: (string-ascii 100),
        location-id: uint,
        start-date: uint,
        end-date: uint,
        activity-type: (string-ascii 50),
        crew-size: uint,
        status: (string-ascii 20),
        insurance-verified: bool,
        approved-by: (optional principal),
        created-at: uint
    }
)

(define-map locations
    uint
    {
        owner: principal,
        address: (string-ascii 200),
        location-type: (string-ascii 50),
        capacity: uint,
        available: bool,
        restrictions: (string-ascii 200),
        registered-at: uint
    }
)

(define-map notifications
    uint
    {
        permit-id: uint,
        recipient: principal,
        message: (string-ascii 500),
        notification-type: (string-ascii 30),
        sent-at: uint,
        acknowledged: bool
    }
)

(define-map crew-members
    uint
    {
        member: principal,
        name: (string-ascii 100),
        role: (string-ascii 50),
        certification: (string-ascii 100),
        permit-id: uint,
        assigned-at: uint,
        active: bool
    }
)

(define-map permit-applicants principal (list 50 uint))
(define-map location-owners principal (list 20 uint))
(define-map permit-notifications uint (list 100 uint))
(define-map permit-crew uint (list 200 uint))

;; Authorization
(define-map authorized-approvers principal bool)

;; Read-only functions
(define-read-only (get-permit (permit-id uint))
    (ok (map-get? permits permit-id))
)

(define-read-only (get-location (location-id uint))
    (ok (map-get? locations location-id))
)

(define-read-only (get-notification (notification-id uint))
    (ok (map-get? notifications notification-id))
)

(define-read-only (get-crew-member (crew-id uint))
    (ok (map-get? crew-members crew-id))
)

(define-read-only (get-applicant-permits (applicant principal))
    (ok (default-to (list) (map-get? permit-applicants applicant)))
)

(define-read-only (get-location-owner-locations (owner principal))
    (ok (default-to (list) (map-get? location-owners owner)))
)

(define-read-only (get-permit-notifications-list (permit-id uint))
    (ok (default-to (list) (map-get? permit-notifications permit-id)))
)

(define-read-only (get-permit-crew-list (permit-id uint))
    (ok (default-to (list) (map-get? permit-crew permit-id)))
)

(define-read-only (is-authorized-approver (approver principal))
    (ok (default-to false (map-get? authorized-approvers approver)))
)

(define-read-only (get-permit-nonce)
    (ok (var-get permit-nonce))
)

(define-read-only (get-location-nonce)
    (ok (var-get location-nonce))
)

;; Public functions

;; Submit permit application
(define-public (submit-permit 
    (production-name (string-ascii 100))
    (location-id uint)
    (start-date uint)
    (end-date uint)
    (activity-type (string-ascii 50))
    (crew-size uint))
    (let
        (
            (permit-id (+ (var-get permit-nonce) u1))
            (current-location (map-get? locations location-id))
        )
        (asserts! (is-some current-location) err-not-found)
        (asserts! (> end-date start-date) err-invalid-params)
        (asserts! (> crew-size u0) err-invalid-params)
        
        (map-set permits permit-id {
            applicant: tx-sender,
            production-name: production-name,
            location-id: location-id,
            start-date: start-date,
            end-date: end-date,
            activity-type: activity-type,
            crew-size: crew-size,
            status: "pending",
            insurance-verified: false,
            approved-by: none,
            created-at: block-height
        })
        
        (map-set permit-applicants tx-sender 
            (unwrap-panic (as-max-len? 
                (append (default-to (list) (map-get? permit-applicants tx-sender)) permit-id) 
                u50)))
        
        (var-set permit-nonce permit-id)
        (ok permit-id)
    )
)

;; Register filming location
(define-public (register-location
    (address (string-ascii 200))
    (location-type (string-ascii 50))
    (capacity uint)
    (restrictions (string-ascii 200)))
    (let
        (
            (location-id (+ (var-get location-nonce) u1))
        )
        (asserts! (> capacity u0) err-invalid-params)
        
        (map-set locations location-id {
            owner: tx-sender,
            address: address,
            location-type: location-type,
            capacity: capacity,
            available: true,
            restrictions: restrictions,
            registered-at: block-height
        })
        
        (map-set location-owners tx-sender 
            (unwrap-panic (as-max-len? 
                (append (default-to (list) (map-get? location-owners tx-sender)) location-id) 
                u20)))
        
        (var-set location-nonce location-id)
        (ok location-id)
    )
)

;; Approve permit
(define-public (approve-permit (permit-id uint))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) 
                     (default-to false (map-get? authorized-approvers tx-sender))) 
                 err-unauthorized)
        (asserts! (is-eq (get status permit-data) "pending") err-invalid-status)
        
        (map-set permits permit-id (merge permit-data {
            status: "approved",
            approved-by: (some tx-sender)
        }))
        
        (ok true)
    )
)

;; Reject permit
(define-public (reject-permit (permit-id uint))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) 
                     (default-to false (map-get? authorized-approvers tx-sender))) 
                 err-unauthorized)
        (asserts! (is-eq (get status permit-data) "pending") err-invalid-status)
        
        (map-set permits permit-id (merge permit-data {
            status: "rejected",
            approved-by: (some tx-sender)
        }))
        
        (ok true)
    )
)

;; Send notification
(define-public (send-notification
    (permit-id uint)
    (recipient principal)
    (message (string-ascii 500))
    (notification-type (string-ascii 30)))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
            (notification-id (+ (var-get notification-nonce) u1))
        )
        (asserts! (is-eq tx-sender (get applicant permit-data)) err-unauthorized)
        
        (map-set notifications notification-id {
            permit-id: permit-id,
            recipient: recipient,
            message: message,
            notification-type: notification-type,
            sent-at: block-height,
            acknowledged: false
        })
        
        (map-set permit-notifications permit-id 
            (unwrap-panic (as-max-len? 
                (append (default-to (list) (map-get? permit-notifications permit-id)) notification-id) 
                u100)))
        
        (var-set notification-nonce notification-id)
        (ok notification-id)
    )
)

;; Acknowledge notification
(define-public (acknowledge-notification (notification-id uint))
    (let
        (
            (notification-data (unwrap! (map-get? notifications notification-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get recipient notification-data)) err-unauthorized)
        
        (map-set notifications notification-id (merge notification-data {
            acknowledged: true
        }))
        
        (ok true)
    )
)

;; Assign crew member
(define-public (assign-crew
    (permit-id uint)
    (member principal)
    (name (string-ascii 100))
    (role (string-ascii 50))
    (certification (string-ascii 100)))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
            (crew-id (+ (var-get crew-nonce) u1))
        )
        (asserts! (is-eq tx-sender (get applicant permit-data)) err-unauthorized)
        (asserts! (is-eq (get status permit-data) "approved") err-permit-not-approved)
        
        (map-set crew-members crew-id {
            member: member,
            name: name,
            role: role,
            certification: certification,
            permit-id: permit-id,
            assigned-at: block-height,
            active: true
        })
        
        (map-set permit-crew permit-id 
            (unwrap-panic (as-max-len? 
                (append (default-to (list) (map-get? permit-crew permit-id)) crew-id) 
                u200)))
        
        (var-set crew-nonce crew-id)
        (ok crew-id)
    )
)

;; Deactivate crew member
(define-public (deactivate-crew (crew-id uint))
    (let
        (
            (crew-data (unwrap! (map-get? crew-members crew-id) err-not-found))
            (permit-data (unwrap! (map-get? permits (get permit-id crew-data)) err-not-found))
        )
        (asserts! (is-eq tx-sender (get applicant permit-data)) err-unauthorized)
        
        (map-set crew-members crew-id (merge crew-data {
            active: false
        }))
        
        (ok true)
    )
)

;; Verify insurance
(define-public (verify-insurance (permit-id uint))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
        )
        (asserts! (or (is-eq tx-sender contract-owner) 
                     (default-to false (map-get? authorized-approvers tx-sender))) 
                 err-unauthorized)
        
        (map-set permits permit-id (merge permit-data {
            insurance-verified: true
        }))
        
        (ok true)
    )
)

;; Update location availability
(define-public (update-location-availability (location-id uint) (available bool))
    (let
        (
            (location-data (unwrap! (map-get? locations location-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get owner location-data)) err-unauthorized)
        
        (map-set locations location-id (merge location-data {
            available: available
        }))
        
        (ok true)
    )
)

;; Complete permit
(define-public (complete-permit (permit-id uint))
    (let
        (
            (permit-data (unwrap! (map-get? permits permit-id) err-not-found))
        )
        (asserts! (is-eq tx-sender (get applicant permit-data)) err-unauthorized)
        (asserts! (is-eq (get status permit-data) "approved") err-invalid-status)
        
        (map-set permits permit-id (merge permit-data {
            status: "completed"
        }))
        
        (ok true)
    )
)

;; Add authorized approver
(define-public (add-authorized-approver (approver principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-set authorized-approvers approver true))
    )
)

;; Remove authorized approver
(define-public (remove-authorized-approver (approver principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (ok (map-delete authorized-approvers approver))
    )
)

