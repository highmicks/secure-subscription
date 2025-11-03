;; subscription-vault.clar
;; Secure vault for holding and releasing assets related to subscriptions

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-balance (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-subscription-active (err u105))
(define-constant err-subscription-expired (err u106))
(define-constant err-already-exists (err u107))
(define-constant err-vault-locked (err u108))

;; Data Variables
(define-data-var next-subscription-id uint u1)
(define-data-var vault-paused bool false)
(define-data-var minimum-subscription-amount uint u1000000) ;; 1 STX in micro-STX
(define-data-var platform-fee-percentage uint u5) ;; 5%

;; Data Maps
(define-map subscriptions
  uint
  {
    subscriber: principal,
    provider: principal,
    amount: uint,
    duration-blocks: uint,
    start-block: uint,
    end-block: uint,
    auto-renew: bool,
    status: (string-ascii 10)
  }
)

(define-map vault-balances
  principal
  uint
)

(define-map provider-earnings
  principal
  uint
)

(define-map subscriber-subscriptions
  principal
  (list 50 uint)
)

(define-map subscription-payments
  uint
  {
    total-paid: uint,
    last-payment-block: uint,
    payment-count: uint
  }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount (var-get platform-fee-percentage)) u100)
)

(define-private (calculate-provider-amount (amount uint))
  (- amount (calculate-platform-fee amount))
)

;; Administrative Functions
(define-public (set-vault-pause (paused bool))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set vault-paused paused))
  )
)

(define-public (set-minimum-subscription-amount (amount uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (> amount u0) err-invalid-amount)
    (ok (var-set minimum-subscription-amount amount))
  )
)

(define-public (set-platform-fee (fee uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (<= fee u20) err-invalid-amount) ;; Max 20% fee
    (ok (var-set platform-fee-percentage fee))
  )
)

;; Vault Management Functions
(define-public (deposit (amount uint))
  (let
    (
      (current-balance (default-to u0 (map-get? vault-balances tx-sender)))
    )
    (asserts! (not (var-get vault-paused)) err-vault-locked)
    (asserts! (> amount u0) err-invalid-amount)
    
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    
    (ok (map-set vault-balances tx-sender (+ current-balance amount)))
  )
)

(define-public (withdraw (amount uint))
  (let
    (
      (current-balance (default-to u0 (map-get? vault-balances tx-sender)))
      (recipient tx-sender)
    )
    (asserts! (not (var-get vault-paused)) err-vault-locked)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= current-balance amount) err-insufficient-balance)
    
    (map-set vault-balances tx-sender (- current-balance amount))
    
    (as-contract (stx-transfer? amount (as-contract tx-sender) recipient))
  )
)

;; Subscription Functions
(define-public (create-subscription
  (provider principal)
  (amount uint)
  (duration-blocks uint)
  (auto-renew bool)
)
  (let
    (
      (subscription-id (var-get next-subscription-id))
      (subscriber-balance (default-to u0 (map-get? vault-balances tx-sender)))
    )
    (asserts! (not (var-get vault-paused)) err-vault-locked)
    (asserts! (>= amount (var-get minimum-subscription-amount)) err-invalid-amount)
    (asserts! (> duration-blocks u0) err-invalid-amount)
    (asserts! (>= subscriber-balance amount) err-insufficient-balance)
    
    ;; Deduct from subscriber balance
    (map-set vault-balances tx-sender (- subscriber-balance amount))
    
    ;; Add to provider earnings
    (let
      (
        (provider-amount (calculate-provider-amount amount))
        (current-earnings (default-to u0 (map-get? provider-earnings provider)))
      )
      (map-set provider-earnings provider (+ current-earnings provider-amount))
    )
    
    ;; Create subscription record
    (map-set subscriptions subscription-id {
      subscriber: tx-sender,
      provider: provider,
      amount: amount,
      duration-blocks: duration-blocks,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height duration-blocks),
      auto-renew: auto-renew,
      status: "active"
    })
    
    ;; Track payment
    (map-set subscription-payments subscription-id {
      total-paid: amount,
      last-payment-block: stacks-block-height,
      payment-count: u1
    })
    
    ;; Add to subscriber's subscription list
    (map-set subscriber-subscriptions tx-sender
      (unwrap-panic (as-max-len?
        (append (default-to (list) (map-get? subscriber-subscriptions tx-sender)) subscription-id)
        u50
      ))
    )
    
    (var-set next-subscription-id (+ subscription-id u1))
    (ok subscription-id)
  )
)

(define-public (cancel-subscription (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions subscription-id) err-not-found))
    )
    (asserts! (is-eq tx-sender (get subscriber subscription)) err-unauthorized)
    (asserts! (is-eq (get status subscription) "active") err-subscription-expired)
    
    (ok (map-set subscriptions subscription-id
      (merge subscription { status: "cancelled" })
    ))
  )
)

(define-public (renew-subscription (subscription-id uint))
  (let
    (
      (subscription (unwrap! (map-get? subscriptions subscription-id) err-not-found))
      (payment-info (unwrap! (map-get? subscription-payments subscription-id) err-not-found))
      (subscriber-balance (default-to u0 (map-get? vault-balances (get subscriber subscription))))
      (amount (get amount subscription))
    )
    (asserts! (is-eq tx-sender (get subscriber subscription)) err-unauthorized)
    (asserts! (>= stacks-block-height (get end-block subscription)) err-subscription-active)
    (asserts! (>= subscriber-balance amount) err-insufficient-balance)
    
    ;; Process payment
    (map-set vault-balances (get subscriber subscription) (- subscriber-balance amount))
    
    (let
      (
        (provider-amount (calculate-provider-amount amount))
        (current-earnings (default-to u0 (map-get? provider-earnings (get provider subscription))))
      )
      (map-set provider-earnings (get provider subscription) (+ current-earnings provider-amount))
    )
    
    ;; Update subscription
    (map-set subscriptions subscription-id
      (merge subscription {
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height (get duration-blocks subscription)),
        status: "active"
      })
    )
    
    ;; Update payment tracking
    (ok (map-set subscription-payments subscription-id
      (merge payment-info {
        total-paid: (+ (get total-paid payment-info) amount),
        last-payment-block: stacks-block-height,
        payment-count: (+ (get payment-count payment-info) u1)
      })
    ))
  )
)

(define-public (claim-earnings)
  (let
    (
      (earnings (default-to u0 (map-get? provider-earnings tx-sender)))
      (recipient tx-sender)
    )
    (asserts! (> earnings u0) err-insufficient-balance)
    
    (map-set provider-earnings tx-sender u0)
    
    (as-contract (stx-transfer? earnings (as-contract tx-sender) recipient))
  )
)

;; Read-only Functions
(define-read-only (get-subscription (subscription-id uint))
  (map-get? subscriptions subscription-id)
)

(define-read-only (get-vault-balance (account principal))
  (default-to u0 (map-get? vault-balances account))
)

(define-read-only (get-provider-earnings (provider principal))
  (default-to u0 (map-get? provider-earnings provider))
)

(define-read-only (get-subscriber-subscriptions (subscriber principal))
  (default-to (list) (map-get? subscriber-subscriptions subscriber))
)

(define-read-only (get-subscription-payments (subscription-id uint))
  (map-get? subscription-payments subscription-id)
)

(define-read-only (is-subscription-active (subscription-id uint))
  (match (map-get? subscriptions subscription-id)
    subscription (and
      (is-eq (get status subscription) "active")
      (< stacks-block-height (get end-block subscription))
    )
    false
  )
)

(define-read-only (get-platform-fee-percentage)
  (var-get platform-fee-percentage)
)

(define-read-only (get-minimum-subscription-amount)
  (var-get minimum-subscription-amount)
)

(define-read-only (is-vault-paused)
  (var-get vault-paused)
)

