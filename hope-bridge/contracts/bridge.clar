;; Hope Bridge - Charity Fundraising Platform Contract
;; Transparent fundraising campaigns with milestone-based fund release and donor tracking

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-campaign-ended (err u104))
(define-constant err-campaign-inactive (err u105))
(define-constant err-goal-not-reached (err u106))
(define-constant err-already-claimed (err u107))
(define-constant err-milestone-incomplete (err u108))

;; Data Variables
(define-data-var campaign-counter uint u0)
(define-data-var donation-counter uint u0)
(define-data-var platform-fee-percentage uint u200) ;; 2%

;; Data Maps
(define-map campaigns
    uint
    {
        organizer: principal,
        title: (string-ascii 128),
        category: (string-ascii 64),
        goal-amount: uint,
        raised-amount: uint,
        deadline: uint,
        created-at: uint,
        is-active: bool,
        funds-withdrawn: uint,
        is-verified: bool,
        milestone-count: uint
    }
)

(define-map campaign-details
    uint
    {
        description: (string-utf8 512),
        beneficiary: (string-ascii 256),
        image-uri: (optional (string-ascii 256)),
        location: (string-ascii 128)
    }
)

(define-map donations
    uint
    {
        campaign-id: uint,
        donor: principal,
        amount: uint,
        donated-at: uint,
        message: (optional (string-utf8 256)),
        is-anonymous: bool
    }
)

(define-map campaign-donations
    uint
    (list 500 uint)
)

(define-map donor-campaigns
    principal
    (list 100 uint)
)

(define-map donor-totals
    {campaign-id: uint, donor: principal}
    uint
)

(define-map milestones
    {campaign-id: uint, milestone-id: uint}
    {
        description: (string-ascii 256),
        target-amount: uint,
        is-completed: bool,
        completed-at: (optional uint),
        funds-released: uint
    }
)

(define-map refund-claimed
    {campaign-id: uint, donor: principal}
    bool
)

;; Read-Only Functions
(define-read-only (get-campaign (campaign-id uint))
    (map-get? campaigns campaign-id)
)

(define-read-only (get-campaign-details (campaign-id uint))
    (map-get? campaign-details campaign-id)
)

(define-read-only (get-donation (donation-id uint))
    (map-get? donations donation-id)
)

(define-read-only (get-campaign-donations (campaign-id uint))
    (default-to (list) (map-get? campaign-donations campaign-id))
)

(define-read-only (get-donor-campaigns (donor principal))
    (default-to (list) (map-get? donor-campaigns donor))
)

(define-read-only (get-donor-total (campaign-id uint) (donor principal))
    (default-to u0 (map-get? donor-totals {campaign-id: campaign-id, donor: donor}))
)

(define-read-only (get-milestone (campaign-id uint) (milestone-id uint))
    (map-get? milestones {campaign-id: campaign-id, milestone-id: milestone-id})
)

(define-read-only (has-claimed-refund (campaign-id uint) (donor principal))
    (default-to false (map-get? refund-claimed {campaign-id: campaign-id, donor: donor}))
)

(define-read-only (get-total-campaigns)
    (var-get campaign-counter)
)

(define-read-only (calculate-success-rate (campaign-id uint))
    (match (get-campaign campaign-id)
        campaign 
            (ok (/ (* (get raised-amount campaign) u10000) (get goal-amount campaign)))
        (err err-not-found)
    )
)

;; Private Functions
(define-private (add-donation-to-campaign (campaign-id uint) (donation-id uint))
    (let ((current-list (default-to (list) (map-get? campaign-donations campaign-id))))
        (map-set campaign-donations campaign-id 
            (unwrap-panic (as-max-len? (append current-list donation-id) u500))
        )
    )
)

(define-private (add-campaign-to-donor (donor principal) (campaign-id uint))
    (let ((current-list (default-to (list) (map-get? donor-campaigns donor))))
        (if (is-none (index-of current-list campaign-id))
            (map-set donor-campaigns donor 
                (unwrap-panic (as-max-len? (append current-list campaign-id) u100))
            )
            true
        )
    )
)

;; Public Functions
(define-public (create-campaign
    (title (string-ascii 128))
    (category (string-ascii 64))
    (goal-amount uint)
    (duration uint)
    (description (string-utf8 512))
    (beneficiary (string-ascii 256))
    (image-uri (optional (string-ascii 256)))
    (location (string-ascii 128))
)
    (let ((campaign-id (+ (var-get campaign-counter) u1)))
        (asserts! (> goal-amount u0) err-invalid-amount)
        (asserts! (> duration u0) err-invalid-amount)
        (asserts! (> (len title) u0) err-invalid-amount)
        
        (map-set campaigns campaign-id {
            organizer: tx-sender,
            title: title,
            category: category,
            goal-amount: goal-amount,
            raised-amount: u0,
            deadline: (+ stacks-block-height duration),
            created-at: stacks-block-height,
            is-active: true,
            funds-withdrawn: u0,
            is-verified: false,
            milestone-count: u0
        })
        
        (map-set campaign-details campaign-id {
            description: description,
            beneficiary: beneficiary,
            image-uri: image-uri,
            location: location
        })
        
        (var-set campaign-counter campaign-id)
        (ok campaign-id)
    )
)

(define-public (donate
    (campaign-id uint)
    (amount uint)
    (message (optional (string-utf8 256)))
    (is-anonymous bool)
)
    (let (
        (campaign (unwrap! (get-campaign campaign-id) err-not-found))
        (donation-id (+ (var-get donation-counter) u1))
        (current-donor-total (get-donor-total campaign-id tx-sender))
    )
        (asserts! (get is-active campaign) err-campaign-inactive)
        (asserts! (<= stacks-block-height (get deadline campaign)) err-campaign-ended)
        (asserts! (> amount u0) err-invalid-amount)
        
        (map-set donations donation-id {
            campaign-id: campaign-id,
            donor: tx-sender,
            amount: amount,
            donated-at: stacks-block-height,
            message: message,
            is-anonymous: is-anonymous
        })
        
        (map-set campaigns campaign-id
            (merge campaign {
                raised-amount: (+ (get raised-amount campaign) amount)
            })
        )
        
        (map-set donor-totals 
            {campaign-id: campaign-id, donor: tx-sender}
            (+ current-donor-total amount)
        )
        
        (add-donation-to-campaign campaign-id donation-id)
        (add-campaign-to-donor tx-sender campaign-id)
        (var-set donation-counter donation-id)
        
        (ok donation-id)
    )
)

(define-public (withdraw-funds (campaign-id uint) (amount uint))
    (let ((campaign (unwrap! (get-campaign campaign-id) err-not-found)))
        (asserts! (is-eq tx-sender (get organizer campaign)) err-unauthorized)
        (asserts! (get is-verified campaign) err-unauthorized)
        (asserts! (>= (get raised-amount campaign) (get goal-amount campaign)) err-goal-not-reached)
        (asserts! (<= amount (- (get raised-amount campaign) (get funds-withdrawn campaign))) err-invalid-amount)
        
        (map-set campaigns campaign-id
            (merge campaign {
                funds-withdrawn: (+ (get funds-withdrawn campaign) amount)
            })
        )
        
        (ok amount)
    )
)

(define-public (add-milestone
    (campaign-id uint)
    (description (string-ascii 256))
    (target-amount uint)
)
    (let (
        (campaign (unwrap! (get-campaign campaign-id) err-not-found))
        (milestone-id (+ (get milestone-count campaign) u1))
    )
        (asserts! (is-eq tx-sender (get organizer campaign)) err-unauthorized)
        (asserts! (> target-amount u0) err-invalid-amount)
        (asserts! (<= target-amount (get goal-amount campaign)) err-invalid-amount)
        
        (map-set milestones {campaign-id: campaign-id, milestone-id: milestone-id} {
            description: description,
            target-amount: target-amount,
            is-completed: false,
            completed-at: none,
            funds-released: u0
        })
        
        (map-set campaigns campaign-id
            (merge campaign {
                milestone-count: milestone-id
            })
        )
        
        (ok milestone-id)
    )
)

(define-public (complete-milestone (campaign-id uint) (milestone-id uint))
    (let (
        (campaign (unwrap! (get-campaign campaign-id) err-not-found))
        (milestone (unwrap! (get-milestone campaign-id milestone-id) err-not-found))
    )
        (asserts! (is-eq tx-sender (get organizer campaign)) err-unauthorized)
        (asserts! (not (get is-completed milestone)) err-already-claimed)
        (asserts! (>= (get raised-amount campaign) (get target-amount milestone)) err-milestone-incomplete)
        
        (map-set milestones {campaign-id: campaign-id, milestone-id: milestone-id}
            (merge milestone {
                is-completed: true,
                completed-at: (some stacks-block-height)
            })
        )
        
        (ok true)
    )
)

(define-public (claim-refund (campaign-id uint))
    (let (
        (campaign (unwrap! (get-campaign campaign-id) err-not-found))
        (donor-total (get-donor-total campaign-id tx-sender))
    )
        (asserts! (> stacks-block-height (get deadline campaign)) err-campaign-ended)
        (asserts! (< (get raised-amount campaign) (get goal-amount campaign)) err-goal-not-reached)
        (asserts! (> donor-total u0) err-invalid-amount)
        (asserts! (not (has-claimed-refund campaign-id tx-sender)) err-already-claimed)
        
        (map-set refund-claimed {campaign-id: campaign-id, donor: tx-sender} true)
        
        (ok donor-total)
    )
)

(define-public (verify-campaign (campaign-id uint))
    (let ((campaign (unwrap! (get-campaign campaign-id) err-not-found)))
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set campaigns campaign-id
            (merge campaign {is-verified: true})
        )
        
        (ok true)
    )
)

(define-public (toggle-campaign-status (campaign-id uint))
    (let ((campaign (unwrap! (get-campaign campaign-id) err-not-found)))
        (asserts! (is-eq tx-sender (get organizer campaign)) err-unauthorized)
        
        (map-set campaigns campaign-id
            (merge campaign {is-active: (not (get is-active campaign))})
        )
        
        (ok true)
    )
)

(define-public (update-platform-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-fee u500) err-invalid-amount) ;; Max 5%
        (var-set platform-fee-percentage new-fee)
        (ok true)
    )
)
