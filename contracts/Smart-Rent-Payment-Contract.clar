(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-payment-not-due (err u105))
(define-constant err-insufficient-payment (err u106))
(define-constant err-property-occupied (err u107))

(define-constant err-maintenance-not-found (err u108))
(define-constant err-invalid-priority (err u109))
(define-constant err-invalid-status (err u110))

(define-constant err-review-exists (err u120))
(define-constant err-tenancy-active (err u121))
(define-constant err-invalid-rating (err u122))
(define-constant err-response-exists (err u123))

(define-constant err-dispute-not-found (err u130))
(define-constant err-dispute-closed (err u131))
(define-constant err-mediator-not-found (err u132))
(define-constant err-already-responded (err u133))
(define-constant err-insufficient-escrow (err u134))
(define-constant err-mediator-exists (err u135))

(define-constant err-proposal-exists (err u140))
(define-constant err-proposal-not-found (err u141))
(define-constant err-proposal-expired (err u142))
(define-constant err-invalid-adjustment (err u143))

(define-constant err-reward-pool-empty (err u150))
(define-constant err-insufficient-rewards (err u151))
(define-constant err-reward-program-inactive (err u152))
(define-constant err-no-rewards-earned (err u153))

(define-data-var next-adjustment-id uint u1)

(define-data-var next-dispute-id uint u1)
(define-data-var next-mediator-id uint u1)

(define-data-var next-review-id uint u1)

(define-data-var next-property-id uint u1)
(define-data-var next-payment-id uint u1)

(define-data-var next-maintenance-id uint u1)

(define-map properties
  { property-id: uint }
  {
    landlord: principal,
    address: (string-ascii 200),
    monthly-rent: uint,
    late-fee-rate: uint,
    grace-period-days: uint,
    created-at: uint
  }
)

(define-map tenancies
  { property-id: uint }
  {
    tenant: principal,
    rent-amount: uint,
    next-due-date: uint,
    lease-start: uint,
    lease-end: uint,
    security-deposit: uint,
    active: bool
  }
)

(define-map payment-history
  { payment-id: uint }
  {
    property-id: uint,
    tenant: principal,
    landlord: principal,
    amount: uint,
    late-fee: uint,
    payment-date: uint,
    due-date: uint,
    payment-type: (string-ascii 20)
  }
)

(define-map tenant-balances
  { property-id: uint, tenant: principal }
  {
    outstanding-rent: uint,
    outstanding-fees: uint,
    last-payment-date: uint
  }
)

(define-map reminder-settings
  { property-id: uint }
  {
    reminder-days-before: uint,
    last-reminder-sent: uint,
    auto-reminders: bool
  }
)

(define-public (create-property (address (string-ascii 200)) (monthly-rent uint) (late-fee-rate uint) (grace-period-days uint))
  (let
    (
      (property-id (var-get next-property-id))
      (current-height stacks-block-height)
    )
    (asserts! (> monthly-rent u0) err-invalid-amount)
    (asserts! (<= late-fee-rate u5000) err-invalid-amount)
    (map-set properties
      { property-id: property-id }
      {
        landlord: tx-sender,
        address: address,
        monthly-rent: monthly-rent,
        late-fee-rate: late-fee-rate,
        grace-period-days: grace-period-days,
        created-at: current-height
      }
    )
    (map-set reminder-settings
      { property-id: property-id }
      {
        reminder-days-before: u3,
        last-reminder-sent: u0,
        auto-reminders: true
      }
    )
    (var-set next-property-id (+ property-id u1))
    (ok property-id)
  )
)

(define-public (add-tenant (property-id uint) (tenant principal) (lease-start uint) (lease-end uint) (security-deposit uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (existing-tenancy (map-get? tenancies { property-id: property-id }))
    )
    (asserts! (is-eq tx-sender (get landlord property)) err-unauthorized)
    (asserts! (is-none existing-tenancy) err-property-occupied)
    (asserts! (> lease-end lease-start) err-invalid-amount)
    
    (map-set tenancies
      { property-id: property-id }
      {
        tenant: tenant,
        rent-amount: (get monthly-rent property),
        next-due-date: (+ lease-start u2592000),
        lease-start: lease-start,
        lease-end: lease-end,
        security-deposit: security-deposit,
        active: true
      }
    )
    (map-set tenant-balances
      { property-id: property-id, tenant: tenant }
      {
        outstanding-rent: u0,
        outstanding-fees: u0,
        last-payment-date: u0
      }
    )
    (ok true)
  )
)

(define-public (pay-rent (property-id uint) (amount uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: property-id }) err-not-found))
      (tenant-balance (default-to 
        { outstanding-rent: u0, outstanding-fees: u0, last-payment-date: u0 }
        (map-get? tenant-balances { property-id: property-id, tenant: tx-sender })
      ))
      (current-height stacks-block-height)
      (due-date (get next-due-date tenancy))
      (rent-amount (get rent-amount tenancy))
      (late-fee (calculate-late-fee property-id current-height due-date rent-amount))
      (total-due (+ rent-amount late-fee (get outstanding-rent tenant-balance) (get outstanding-fees tenant-balance)))
      (payment-id (var-get next-payment-id))
    )
    (asserts! (is-eq tx-sender (get tenant tenancy)) err-unauthorized)
    (asserts! (get active tenancy) err-not-found)
    (asserts! (>= amount rent-amount) err-insufficient-payment)
    
    (try! (stx-transfer? amount tx-sender (get landlord property)))
    
    (map-set payment-history
      { payment-id: payment-id }
      {
        property-id: property-id,
        tenant: tx-sender,
        landlord: (get landlord property),
        amount: amount,
        late-fee: late-fee,
        payment-date: current-height,
        due-date: due-date,
        payment-type: "rent"
      }
    )
    
    (let
      (
        (remaining-balance (if (>= amount total-due) u0 (- total-due amount)))
      )
      (map-set tenant-balances
        { property-id: property-id, tenant: tx-sender }
        {
          outstanding-rent: (if (> remaining-balance u0) remaining-balance u0),
          outstanding-fees: u0,
          last-payment-date: current-height
        }
      )
      
      (if (>= amount total-due)
        (map-set tenancies
          { property-id: property-id }
          (merge tenancy { next-due-date: (+ due-date u2592000) })
        )
        true
      )
    )
    
    (var-set next-payment-id (+ payment-id u1))
    (ok payment-id)
  )
)

(define-private (calculate-late-fee (property-id uint) (current-height uint) (due-date uint) (rent-amount uint))
  (let
    (
      (property (unwrap-panic (map-get? properties { property-id: property-id })))
      (grace-period (get grace-period-days property))
      (late-fee-rate (get late-fee-rate property))
      (grace-end (+ due-date (* grace-period u144)))
    )
    (if (> current-height grace-end)
      (/ (* rent-amount late-fee-rate) u10000)
      u0
    )
  )
)

(define-public (update-reminder-settings (property-id uint) (reminder-days-before uint) (auto-reminders bool))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (current-settings (unwrap! (map-get? reminder-settings { property-id: property-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get landlord property)) err-unauthorized)
    
    (map-set reminder-settings
      { property-id: property-id }
      (merge current-settings 
        {
          reminder-days-before: reminder-days-before,
          auto-reminders: auto-reminders
        }
      )
    )
    (ok true)
  )
)

(define-public (send-payment-reminder (property-id uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: property-id }) err-not-found))
      (settings (unwrap! (map-get? reminder-settings { property-id: property-id }) err-not-found))
      (current-height stacks-block-height)
      (due-date (get next-due-date tenancy))
      (reminder-threshold (- due-date (* (get reminder-days-before settings) u144)))
    )
    (asserts! (or 
      (is-eq tx-sender (get landlord property))
      (is-eq tx-sender (get tenant tenancy))
    ) err-unauthorized)
    (asserts! (>= current-height reminder-threshold) err-payment-not-due)
    
    (map-set reminder-settings
      { property-id: property-id }
      (merge settings { last-reminder-sent: current-height })
    )
    (ok true)
  )
)

(define-public (terminate-tenancy (property-id uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: property-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get landlord property)) err-unauthorized)
    (asserts! (get active tenancy) err-not-found)
    
    (map-set tenancies
      { property-id: property-id }
      (merge tenancy { active: false })
    )
    (ok true)
  )
)

(define-read-only (get-property (property-id uint))
  (map-get? properties { property-id: property-id })
)

(define-read-only (get-tenancy (property-id uint))
  (map-get? tenancies { property-id: property-id })
)

(define-read-only (get-tenant-balance (property-id uint) (tenant principal))
  (map-get? tenant-balances { property-id: property-id, tenant: tenant })
)

(define-read-only (get-payment-history (payment-id uint))
  (map-get? payment-history { payment-id: payment-id })
)

(define-read-only (get-reminder-settings (property-id uint))
  (map-get? reminder-settings { property-id: property-id })
)

(define-read-only (check-payment-due (property-id uint))
  (match (map-get? tenancies { property-id: property-id })
    tenancy
    (let
      (
        (current-height stacks-block-height)
        (due-date (get next-due-date tenancy))
        (property (unwrap-panic (map-get? properties { property-id: property-id })))
        (late-fee (calculate-late-fee property-id current-height due-date (get rent-amount tenancy)))
      )
      (some {
        due-date: due-date,
        amount-due: (get rent-amount tenancy),
        late-fee: late-fee,
        is-overdue: (> current-height due-date),
        days-overdue: (if (> current-height due-date) (/ (- current-height due-date) u144) u0)
      })
    )
    none
  )
)

(define-read-only (get-property-count)
  (- (var-get next-property-id) u1)
)

(define-read-only (get-payment-count)
  (- (var-get next-payment-id) u1)
)


(define-map maintenance-requests
  { maintenance-id: uint }
  {
    property-id: uint,
    tenant: principal,
    landlord: principal,
    description: (string-ascii 500),
    priority: uint,
    status: uint,
    created-at: uint,
    updated-at: uint,
    completed-at: uint
  }
)

(define-public (submit-maintenance-request (property-id uint) (description (string-ascii 500)) (priority uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: property-id }) err-not-found))
      (maintenance-id (var-get next-maintenance-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get tenant tenancy)) err-unauthorized)
    (asserts! (get active tenancy) err-not-found)
    (asserts! (<= priority u3) err-invalid-priority)
    (asserts! (> priority u0) err-invalid-priority)
    
    (map-set maintenance-requests
      { maintenance-id: maintenance-id }
      {
        property-id: property-id,
        tenant: tx-sender,
        landlord: (get landlord property),
        description: description,
        priority: priority,
        status: u1,
        created-at: current-height,
        updated-at: current-height,
        completed-at: u0
      }
    )
    (var-set next-maintenance-id (+ maintenance-id u1))
    (ok maintenance-id)
  )
)

(define-public (update-maintenance-status (maintenance-id uint) (new-status uint))
  (let
    (
      (request (unwrap! (map-get? maintenance-requests { maintenance-id: maintenance-id }) err-maintenance-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get landlord request)) err-unauthorized)
    (asserts! (<= new-status u4) err-invalid-status)
    (asserts! (> new-status u0) err-invalid-status)
    
    (map-set maintenance-requests
      { maintenance-id: maintenance-id }
      (merge request {
        status: new-status,
        updated-at: current-height,
        completed-at: (if (is-eq new-status u4) current-height u0)
      })
    )
    (ok true)
  )
)

(define-read-only (get-maintenance-request (maintenance-id uint))
  (map-get? maintenance-requests { maintenance-id: maintenance-id })
)

(define-read-only (get-maintenance-count)
  (- (var-get next-maintenance-id) u1)
)


(define-map property-reviews
  { review-id: uint }
  {
    property-id: uint,
    tenant: principal,
    landlord: principal,
    rating: uint,
    comment: (string-ascii 300),
    created-at: uint,
    verified-tenancy: bool
  }
)

(define-map landlord-responses
  { review-id: uint }
  {
    response: (string-ascii 300),
    responded-at: uint
  }
)

(define-map tenant-review-status
  { property-id: uint, tenant: principal }
  {
    has-reviewed: bool,
    review-id: uint
  }
)

(define-public (submit-property-review (property-id uint) (rating uint) (comment (string-ascii 300)))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (map-get? tenancies { property-id: property-id }))
      (existing-review (map-get? tenant-review-status { property-id: property-id, tenant: tx-sender }))
      (review-id (var-get next-review-id))
      (current-height stacks-block-height)
    )
    (asserts! (>= rating u1) err-invalid-rating)
    (asserts! (<= rating u5) err-invalid-rating)
    (asserts! (is-none existing-review) err-review-exists)
    
    (match tenancy
      past-tenancy
      (begin
        (asserts! (not (get active past-tenancy)) err-tenancy-active)
        (asserts! (is-eq tx-sender (get tenant past-tenancy)) err-unauthorized)
        
        (map-set property-reviews
          { review-id: review-id }
          {
            property-id: property-id,
            tenant: tx-sender,
            landlord: (get landlord property),
            rating: rating,
            comment: comment,
            created-at: current-height,
            verified-tenancy: true
          }
        )
        
        (map-set tenant-review-status
          { property-id: property-id, tenant: tx-sender }
          {
            has-reviewed: true,
            review-id: review-id
          }
        )
        
        (var-set next-review-id (+ review-id u1))
        (ok review-id)
      )
      err-not-found
    )
  )
)

(define-public (respond-to-review (review-id uint) (response (string-ascii 300)))
  (let
    (
      (review (unwrap! (map-get? property-reviews { review-id: review-id }) err-not-found))
      (existing-response (map-get? landlord-responses { review-id: review-id }))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get landlord review)) err-unauthorized)
    (asserts! (is-none existing-response) err-response-exists)
    
    (map-set landlord-responses
      { review-id: review-id }
      {
        response: response,
        responded-at: current-height
      }
    )
    (ok true)
  )
)

(define-read-only (get-property-review (review-id uint))
  (map-get? property-reviews { review-id: review-id })
)

(define-read-only (get-landlord-response (review-id uint))
  (map-get? landlord-responses { review-id: review-id })
)

(define-read-only (get-tenant-review-status (property-id uint) (tenant principal))
  (map-get? tenant-review-status { property-id: property-id, tenant: tenant })
)

(define-read-only (get-review-count)
  (- (var-get next-review-id) u1)
)


(define-map disputes
  { dispute-id: uint }
  {
    property-id: uint,
    plaintiff: principal,
    defendant: principal,
    dispute-type: uint,
    amount: uint,
    description: (string-ascii 300),
    status: uint,
    mediator: (optional principal),
    created-at: uint,
    resolved-at: uint
  }
)

(define-map dispute-responses
  { dispute-id: uint }
  {
    response: (string-ascii 300),
    evidence: (string-ascii 200),
    responded-at: uint
  }
)

(define-map mediators
  { mediator-id: uint }
  {
    mediator: principal,
    name: (string-ascii 50),
    disputes-resolved: uint,
    active: bool,
    registered-at: uint
  }
)

(define-map dispute-escrow
  { dispute-id: uint }
  {
    amount: uint,
    deposited-by: principal
  }
)

(define-public (register-mediator (name (string-ascii 50)))
  (let
    (
      (mediator-id (var-get next-mediator-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-none (map-get? mediators { mediator-id: mediator-id })) err-mediator-exists)
    
    (map-set mediators
      { mediator-id: mediator-id }
      {
        mediator: tx-sender,
        name: name,
        disputes-resolved: u0,
        active: true,
        registered-at: current-height
      }
    )
    (var-set next-mediator-id (+ mediator-id u1))
    (ok mediator-id)
  )
)

(define-public (file-dispute (property-id uint) (defendant principal) (dispute-type uint) (amount uint) (description (string-ascii 300)))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (dispute-id (var-get next-dispute-id))
      (current-height stacks-block-height)
    )
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (<= dispute-type u4) err-invalid-amount)
    (asserts! (> dispute-type u0) err-invalid-amount)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (map-set disputes
      { dispute-id: dispute-id }
      {
        property-id: property-id,
        plaintiff: tx-sender,
        defendant: defendant,
        dispute-type: dispute-type,
        amount: amount,
        description: description,
        status: u1,
        mediator: none,
        created-at: current-height,
        resolved-at: u0
      }
    )
    
    (map-set dispute-escrow
      { dispute-id: dispute-id }
      {
        amount: amount,
        deposited-by: tx-sender
      }
    )
    
    (var-set next-dispute-id (+ dispute-id u1))
    (ok dispute-id)
  )
)

(define-public (respond-to-dispute (dispute-id uint) (response (string-ascii 300)) (evidence (string-ascii 200)))
  (let
    (
      (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) err-dispute-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get defendant dispute)) err-unauthorized)
    (asserts! (is-eq (get status dispute) u1) err-dispute-closed)
    (asserts! (is-none (map-get? dispute-responses { dispute-id: dispute-id })) err-already-responded)
    
    (map-set dispute-responses
      { dispute-id: dispute-id }
      {
        response: response,
        evidence: evidence,
        responded-at: current-height
      }
    )
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute { status: u2 })
    )
    (ok true)
  )
)

(define-public (assign-mediator (dispute-id uint) (mediator-principal principal))
  (let
    (
      (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) err-dispute-not-found))
    )
    (asserts! (is-eq (get status dispute) u2) err-dispute-closed)
    (asserts! (or (is-eq tx-sender (get plaintiff dispute)) (is-eq tx-sender (get defendant dispute))) err-unauthorized)
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute { mediator: (some mediator-principal), status: u3 })
    )
    (ok true)
  )
)

(define-public (resolve-dispute (dispute-id uint) (winner-gets-amount uint))
  (let
    (
      (dispute (unwrap! (map-get? disputes { dispute-id: dispute-id }) err-dispute-not-found))
      (escrow (unwrap! (map-get? dispute-escrow { dispute-id: dispute-id }) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (unwrap! (get mediator dispute) err-mediator-not-found)) err-unauthorized)
    (asserts! (is-eq (get status dispute) u3) err-dispute-closed)
    (asserts! (<= winner-gets-amount (get amount escrow)) err-invalid-amount)
    
    (if (> winner-gets-amount u0)
      (try! (as-contract (stx-transfer? winner-gets-amount tx-sender (get plaintiff dispute))))
      true
    )
    
    (let ((remaining (- (get amount escrow) winner-gets-amount)))
      (if (> remaining u0)
        (try! (as-contract (stx-transfer? remaining tx-sender (get defendant dispute))))
        true
      )
    )
    
    (map-set disputes
      { dispute-id: dispute-id }
      (merge dispute { status: u4, resolved-at: current-height })
    )
    (ok true)
  )
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes { dispute-id: dispute-id })
)

(define-read-only (get-dispute-response (dispute-id uint))
  (map-get? dispute-responses { dispute-id: dispute-id })
)

(define-read-only (get-mediator-by-id (mediator-id uint))
  (map-get? mediators { mediator-id: mediator-id })
)

(define-map rent-adjustments
  { adjustment-id: uint }
  {
    property-id: uint,
    landlord: principal,
    tenant: principal,
    current-rent: uint,
    proposed-rent: uint,
    reason: (string-ascii 200),
    proposed-at: uint,
    expires-at: uint,
    status: uint
  }
)

(define-map adjustment-history
  { property-id: uint, adjustment-id: uint }
  {
    old-rent: uint,
    new-rent: uint,
    approved-at: uint
  }
)

(define-public (propose-rent-adjustment (property-id uint) (new-rent uint) (reason (string-ascii 200)) (expiry-blocks uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: property-id }) err-not-found))
      (adjustment-id (var-get next-adjustment-id))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get landlord property)) err-unauthorized)
    (asserts! (get active tenancy) err-not-found)
    (asserts! (> new-rent u0) err-invalid-amount)
    (asserts! (not (is-eq new-rent (get rent-amount tenancy))) err-invalid-adjustment)
    
    (map-set rent-adjustments
      { adjustment-id: adjustment-id }
      {
        property-id: property-id,
        landlord: tx-sender,
        tenant: (get tenant tenancy),
        current-rent: (get rent-amount tenancy),
        proposed-rent: new-rent,
        reason: reason,
        proposed-at: current-height,
        expires-at: (+ current-height expiry-blocks),
        status: u1
      }
    )
    (var-set next-adjustment-id (+ adjustment-id u1))
    (ok adjustment-id)
  )
)

(define-public (respond-to-adjustment (adjustment-id uint) (accept bool))
  (let
    (
      (adjustment (unwrap! (map-get? rent-adjustments { adjustment-id: adjustment-id }) err-proposal-not-found))
      (tenancy (unwrap! (map-get? tenancies { property-id: (get property-id adjustment) }) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get tenant adjustment)) err-unauthorized)
    (asserts! (is-eq (get status adjustment) u1) err-proposal-expired)
    (asserts! (< current-height (get expires-at adjustment)) err-proposal-expired)
    
    (if accept
      (begin
        (map-set tenancies
          { property-id: (get property-id adjustment) }
          (merge tenancy { rent-amount: (get proposed-rent adjustment) })
        )
        (map-set adjustment-history
          { property-id: (get property-id adjustment), adjustment-id: adjustment-id }
          {
            old-rent: (get current-rent adjustment),
            new-rent: (get proposed-rent adjustment),
            approved-at: current-height
          }
        )
        (map-set rent-adjustments
          { adjustment-id: adjustment-id }
          (merge adjustment { status: u2 })
        )
      )
      (map-set rent-adjustments
        { adjustment-id: adjustment-id }
        (merge adjustment { status: u3 })
      )
    )
    (ok accept)
  )
)

(define-read-only (get-rent-adjustment (adjustment-id uint))
  (map-get? rent-adjustments { adjustment-id: adjustment-id })
)

(define-read-only (get-adjustment-history (property-id uint) (adjustment-id uint))
  (map-get? adjustment-history { property-id: property-id, adjustment-id: adjustment-id })
)

(define-map reward-programs
  { property-id: uint }
  {
    active: bool,
    points-per-payment: uint,
    pool-balance: uint,
    total-distributed: uint,
    created-at: uint
  }
)

(define-map tenant-rewards
  { property-id: uint, tenant: principal }
  {
    points-earned: uint,
    total-claimed: uint,
    last-reward-date: uint,
    payment-streak: uint
  }
)

(define-public (setup-reward-program (property-id uint) (points-per-payment uint) (initial-pool uint))
  (let
    (
      (property (unwrap! (map-get? properties { property-id: property-id }) err-not-found))
      (current-height stacks-block-height)
    )
    (asserts! (is-eq tx-sender (get landlord property)) err-unauthorized)
    (asserts! (> points-per-payment u0) err-invalid-amount)
    (asserts! (> initial-pool u0) err-invalid-amount)
    
    (try! (stx-transfer? initial-pool tx-sender (as-contract tx-sender)))
    
    (map-set reward-programs
      { property-id: property-id }
      {
        active: true,
        points-per-payment: points-per-payment,
        pool-balance: initial-pool,
        total-distributed: u0,
        created-at: current-height
      }
    )
    (ok true)
  )
)

(define-public (award-loyalty-points (property-id uint) (tenant principal))
  (let
    (
      (program (unwrap! (map-get? reward-programs { property-id: property-id }) err-not-found))
      (rewards (default-to
        { points-earned: u0, total-claimed: u0, last-reward-date: u0, payment-streak: u0 }
        (map-get? tenant-rewards { property-id: property-id, tenant: tenant })
      ))
      (current-height stacks-block-height)
      (new-streak (+ (get payment-streak rewards) u1))
      (bonus-multiplier (if (>= new-streak u6) u2 u1))
      (points-to-award (* (get points-per-payment program) bonus-multiplier))
    )
    (asserts! (get active program) err-reward-program-inactive)
    
    (map-set tenant-rewards
      { property-id: property-id, tenant: tenant }
      {
        points-earned: (+ (get points-earned rewards) points-to-award),
        total-claimed: (get total-claimed rewards),
        last-reward-date: current-height,
        payment-streak: new-streak
      }
    )
    (ok points-to-award)
  )
)

(define-public (claim-rewards (property-id uint))
  (let
    (
      (program (unwrap! (map-get? reward-programs { property-id: property-id }) err-not-found))
      (rewards (unwrap! (map-get? tenant-rewards { property-id: property-id, tenant: tx-sender }) err-not-found))
      (points (get points-earned rewards))
      (current-height stacks-block-height)
    )
    (asserts! (get active program) err-reward-program-inactive)
    (asserts! (> points u0) err-no-rewards-earned)
    (asserts! (>= (get pool-balance program) points) err-insufficient-rewards)
    
    (try! (as-contract (stx-transfer? points tx-sender tx-sender)))
    
    (map-set tenant-rewards
      { property-id: property-id, tenant: tx-sender }
      (merge rewards {
        points-earned: u0,
        total-claimed: (+ (get total-claimed rewards) points)
      })
    )
    
    (map-set reward-programs
      { property-id: property-id }
      (merge program {
        pool-balance: (- (get pool-balance program) points),
        total-distributed: (+ (get total-distributed program) points)
      })
    )
    (ok points)
  )
)

(define-read-only (get-reward-program (property-id uint))
  (map-get? reward-programs { property-id: property-id })
)

(define-read-only (get-tenant-rewards (property-id uint) (tenant principal))
  (map-get? tenant-rewards { property-id: property-id, tenant: tenant })
)