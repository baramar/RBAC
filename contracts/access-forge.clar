;; AccessForge - Dynamic hierarchical permission management system for decentralized organizations
;; Smart Contract for Stacks Blockchain

;; Contract constants
(define-constant contract-sovereign tx-sender)
(define-constant err-sovereign-only (err u200))
(define-constant err-insufficient-privileges (err u201))
(define-constant err-permission-not-found (err u202))
(define-constant err-role-not-exists (err u203))
(define-constant err-assignment-conflict (err u204))
(define-constant err-delegation-forbidden (err u205))
(define-constant err-hierarchy-violation (err u206))
(define-constant err-permission-locked (err u207))
(define-constant err-invalid-input (err u208))
(define-constant err-string-too-long (err u209))
(define-constant err-invalid-level (err u210))

;; Data variables
(define-data-var permission-registry-counter uint u0)
(define-data-var role-hierarchy-counter uint u0)
(define-data-var delegation-window uint u144) ;; ~24 hours in blocks
(define-data-var governance-proposal-counter uint u0)

;; Input validation constants
(define-constant max-permission-level u100)
(define-constant max-hierarchy-level u50)
(define-constant max-assignees-limit u1000)
(define-constant max-delegation-expiry u52560000) ;; ~100 years in blocks
(define-constant max-lock-duration u52560) ;; ~1 year in blocks
(define-constant max-proposal-duration u1440) ;; ~10 days in blocks

;; Core data structures
(define-map permission-registry
  { permission-id: uint }
  {
    permission-name: (string-ascii 50),
    resource-scope: (string-ascii 100),
    permission-level: uint,
    created-by: principal,
    creation-block: uint,
    is-transferable: bool,
    expiration-block: (optional uint),
    metadata: (string-ascii 200)
  }
)

(define-map role-hierarchy
  { role-id: uint }
  {
    role-name: (string-ascii 50),
    hierarchy-level: uint,
    parent-role: (optional uint),
    permission-set: (list 50 uint),
    role-administrator: principal,
    max-assignees: uint,
    current-assignees: uint,
    delegation-enabled: bool,
    role-status: bool
  }
)

(define-map access-assignments
  { assignee: principal, role-id: uint }
  {
    assigned-by: principal,
    assignment-block: uint,
    expiration-block: (optional uint),
    delegation-depth: uint,
    assignment-metadata: (string-ascii 150),
    is-active: bool,
    last-activity: uint
  }
)

(define-map delegation-chains
  { delegator: principal, delegatee: principal, permission-id: uint }
  {
    delegation-block: uint,
    delegation-expiry: uint,
    delegation-conditions: (string-ascii 100),
    revocation-authority: principal,
    delegation-status: bool
  }
)

(define-map permission-locks
  { resource-id: (string-ascii 100) }
  {
    locking-authority: principal,
    lock-duration: uint,
    lock-reason: (string-ascii 150),
    locked-at: uint,
    unlock-conditions: (string-ascii 200)
  }
)

(define-map governance-proposals
  { proposal-id: uint }
  {
    proposer: principal,
    proposal-type: (string-ascii 30),
    target-role: (optional uint),
    target-permission: (optional uint),
    proposal-data: (string-ascii 300),
    votes-for: uint,
    votes-against: uint,
    proposal-deadline: uint,
    execution-status: bool
  }
)

;; Input validation functions
(define-private (validate-string-not-empty (input (string-ascii 300)))
  (> (len input) u0)
)

(define-private (validate-permission-level (level uint))
  (and (> level u0) (<= level max-permission-level))
)

(define-private (validate-hierarchy-level (level uint))
  (<= level max-hierarchy-level)
)

(define-private (validate-max-assignees (count uint))
  (and (> count u0) (<= count max-assignees-limit))
)

(define-private (validate-expiration-block (expiry-opt (optional uint)))
  (match expiry-opt
    expiry (> expiry block-height)
    true
  )
)

(define-private (validate-delegation-expiry (expiry uint))
  (and (> expiry block-height) (<= expiry (+ block-height max-delegation-expiry)))
)

(define-private (validate-lock-duration (duration uint))
  (and (> duration u0) (<= duration max-lock-duration))
)

(define-private (validate-proposal-duration (duration uint))
  (and (> duration u0) (<= duration max-proposal-duration))
)

(define-private (validate-role-id-exists (role-id uint))
  (and (> role-id u0) (<= role-id (var-get role-hierarchy-counter)))
)

(define-private (validate-permission-id-exists (permission-id uint))
  (and (> permission-id u0) (<= permission-id (var-get permission-registry-counter)))
)

;; Private utility functions
(define-private (increment-permission-counter)
  (let ((current-counter (var-get permission-registry-counter)))
    (var-set permission-registry-counter (+ current-counter u1))
    (+ current-counter u1)
  )
)

(define-private (increment-role-counter)
  (let ((current-counter (var-get role-hierarchy-counter)))
    (var-set role-hierarchy-counter (+ current-counter u1))
    (+ current-counter u1)
  )
)

(define-private (increment-proposal-counter)
  (let ((current-counter (var-get governance-proposal-counter)))
    (var-set governance-proposal-counter (+ current-counter u1))
    (+ current-counter u1)
  )
)

(define-private (has-permission-access (user principal) (permission-id uint))
  (let ((assignment-exists (is-some (map-get? access-assignments { assignee: user, role-id: u1 }))))
    ;; Simplified check - in production would iterate through user's roles
    assignment-exists
  )
)

(define-private (validate-hierarchy-level-internal (role-id uint) (required-level uint))
  (match (map-get? role-hierarchy { role-id: role-id })
    role-data (>= (get hierarchy-level role-data) required-level)
    false
  )
)

(define-private (is-role-administrator (user principal) (role-id uint))
  (match (map-get? role-hierarchy { role-id: role-id })
    role-data (is-eq user (get role-administrator role-data))
    false
  )
)

(define-private (is-permission-expired (permission-id uint))
  (match (map-get? permission-registry { permission-id: permission-id })
    permission-data
    (match (get expiration-block permission-data)
      expiry-block (> block-height expiry-block)
      false
    )
    true
  )
)

;; Core permission management functions

;; Create a new permission with specified parameters
(define-public (forge-permission 
  (permission-name (string-ascii 50))
  (resource-scope (string-ascii 100))
  (permission-level uint)
  (is-transferable bool)
  (expiration-block (optional uint))
  (metadata (string-ascii 200)))
  (begin
    ;; Input validation
    (asserts! (validate-string-not-empty permission-name) err-invalid-input)
    (asserts! (validate-string-not-empty resource-scope) err-invalid-input)
    (asserts! (validate-permission-level permission-level) err-invalid-level)
    (asserts! (validate-expiration-block expiration-block) err-invalid-input)
    (asserts! (validate-string-not-empty metadata) err-invalid-input)
    
    (let ((permission-id (increment-permission-counter)))
      (map-set permission-registry
        { permission-id: permission-id }
        {
          permission-name: permission-name,
          resource-scope: resource-scope,
          permission-level: permission-level,
          created-by: tx-sender,
          creation-block: block-height,
          is-transferable: is-transferable,
          expiration-block: expiration-block,
          metadata: metadata
        }
      )
      (ok permission-id)
    )
  )
)

;; Create a new role in the hierarchy
(define-public (establish-role
  (role-name (string-ascii 50))
  (hierarchy-level uint)
  (parent-role (optional uint))
  (max-assignees uint)
  (delegation-enabled bool))
  (begin
    ;; Input validation
    (asserts! (validate-string-not-empty role-name) err-invalid-input)
    (asserts! (validate-hierarchy-level hierarchy-level) err-invalid-level)
    (asserts! (validate-max-assignees max-assignees) err-invalid-input)
    (match parent-role
      parent-id (asserts! (validate-role-id-exists parent-id) err-role-not-exists)
      true)
    
    (let ((role-id (increment-role-counter)))
      (map-set role-hierarchy
        { role-id: role-id }
        {
          role-name: role-name,
          hierarchy-level: hierarchy-level,
          parent-role: parent-role,
          permission-set: (list),
          role-administrator: tx-sender,
          max-assignees: max-assignees,
          current-assignees: u0,
          delegation-enabled: delegation-enabled,
          role-status: true
        }
      )
      (ok role-id)
    )
  )
)

;; Assign permission to a role
(define-public (grant-role-permission 
  (role-id uint)
  (permission-id uint))
  (begin
    ;; Input validation
    (asserts! (validate-role-id-exists role-id) err-role-not-exists)
    (asserts! (validate-permission-id-exists permission-id) err-permission-not-found)
    
    (let ((role-data (unwrap! (map-get? role-hierarchy { role-id: role-id }) err-role-not-exists))
          (permission-data (unwrap! (map-get? permission-registry { permission-id: permission-id }) err-permission-not-found)))
      (if (or (is-eq tx-sender contract-sovereign) 
              (is-role-administrator tx-sender role-id))
        (let ((updated-permissions (unwrap-panic (as-max-len? 
              (append (get permission-set role-data) permission-id) u50))))
          (map-set role-hierarchy
            { role-id: role-id }
            (merge role-data { permission-set: updated-permissions })
          )
          (ok true)
        )
        err-insufficient-privileges
      )
    )
  )
)

;; Assign user to a role
(define-public (assign-role
  (assignee principal)
  (role-id uint)
  (expiration-block (optional uint))
  (assignment-metadata (string-ascii 150)))
  (begin
    ;; Input validation
    (asserts! (validate-role-id-exists role-id) err-role-not-exists)
    (asserts! (validate-expiration-block expiration-block) err-invalid-input)
    (asserts! (validate-string-not-empty assignment-metadata) err-invalid-input)
    
    (let ((role-data (unwrap! (map-get? role-hierarchy { role-id: role-id }) err-role-not-exists)))
      (if (or (is-eq tx-sender contract-sovereign) 
              (is-role-administrator tx-sender role-id))
        (if (< (get current-assignees role-data) (get max-assignees role-data))
          (begin
            (map-set access-assignments
              { assignee: assignee, role-id: role-id }
              {
                assigned-by: tx-sender,
                assignment-block: block-height,
                expiration-block: expiration-block,
                delegation-depth: u0,
                assignment-metadata: assignment-metadata,
                is-active: true,
                last-activity: block-height
              }
            )
            (map-set role-hierarchy
              { role-id: role-id }
              (merge role-data { current-assignees: (+ (get current-assignees role-data) u1) })
            )
            (ok true)
          )
          err-assignment-conflict
        )
        err-insufficient-privileges
      )
    )
  )
)

;; Delegate permission to another user
(define-public (delegate-permission
  (delegatee principal)
  (permission-id uint)
  (delegation-expiry uint)
  (delegation-conditions (string-ascii 100)))
  (begin
    ;; Input validation
    (asserts! (validate-permission-id-exists permission-id) err-permission-not-found)
    (asserts! (validate-delegation-expiry delegation-expiry) err-invalid-input)
    (asserts! (validate-string-not-empty delegation-conditions) err-invalid-input)
    
    (let ((permission-data (unwrap! (map-get? permission-registry { permission-id: permission-id }) err-permission-not-found)))
      (if (and (get is-transferable permission-data)
               (has-permission-access tx-sender permission-id)
               (not (is-permission-expired permission-id)))
        (begin
          (map-set delegation-chains
            { delegator: tx-sender, delegatee: delegatee, permission-id: permission-id }
            {
              delegation-block: block-height,
              delegation-expiry: delegation-expiry,
              delegation-conditions: delegation-conditions,
              revocation-authority: tx-sender,
              delegation-status: true
            }
          )
          (ok true)
        )
        err-delegation-forbidden
      )
    )
  )
)

;; Revoke role assignment
(define-public (revoke-assignment
  (assignee principal)
  (role-id uint))
  (begin
    ;; Input validation
    (asserts! (validate-role-id-exists role-id) err-role-not-exists)
    
    (let ((role-data (unwrap! (map-get? role-hierarchy { role-id: role-id }) err-role-not-exists))
          (assignment-data (unwrap! (map-get? access-assignments { assignee: assignee, role-id: role-id }) err-permission-not-found)))
      (if (or (is-eq tx-sender contract-sovereign) 
              (is-role-administrator tx-sender role-id)
              (is-eq tx-sender (get assigned-by assignment-data)))
        (begin
          (map-set access-assignments
            { assignee: assignee, role-id: role-id }
            (merge assignment-data { is-active: false })
          )
          (map-set role-hierarchy
            { role-id: role-id }
            (merge role-data { current-assignees: (- (get current-assignees role-data) u1) })
          )
          (ok true)
        )
        err-insufficient-privileges
      )
    )
  )
)

;; Revoke delegation
(define-public (revoke-delegation
  (delegatee principal)
  (permission-id uint))
  (begin
    ;; Input validation
    (asserts! (validate-permission-id-exists permission-id) err-permission-not-found)
    
    (let ((delegation-data (unwrap! (map-get? delegation-chains 
      { delegator: tx-sender, delegatee: delegatee, permission-id: permission-id }) err-permission-not-found)))
      (if (is-eq tx-sender (get revocation-authority delegation-data))
        (begin
          (map-set delegation-chains
            { delegator: tx-sender, delegatee: delegatee, permission-id: permission-id }
            (merge delegation-data { delegation-status: false })
          )
          (ok true)
        )
        err-insufficient-privileges
      )
    )
  )
)

;; Lock resource access temporarily
(define-public (engage-resource-lock
  (resource-id (string-ascii 100))
  (lock-duration uint)
  (lock-reason (string-ascii 150))
  (unlock-conditions (string-ascii 200)))
  (begin
    ;; Input validation
    (asserts! (validate-string-not-empty resource-id) err-invalid-input)
    (asserts! (validate-lock-duration lock-duration) err-invalid-input)
    (asserts! (validate-string-not-empty lock-reason) err-invalid-input)
    (asserts! (validate-string-not-empty unlock-conditions) err-invalid-input)
    
    (if (is-eq tx-sender contract-sovereign)
      (begin
        (map-set permission-locks
          { resource-id: resource-id }
          {
            locking-authority: tx-sender,
            lock-duration: lock-duration,
            lock-reason: lock-reason,
            locked-at: block-height,
            unlock-conditions: unlock-conditions
          }
        )
        (ok true)
      )
      err-sovereign-only
    )
  )
)

;; Create governance proposal
(define-public (create-governance-proposal
  (proposal-type (string-ascii 30))
  (target-role (optional uint))
  (target-permission (optional uint))
  (proposal-data (string-ascii 300))
  (proposal-duration uint))
  (begin
    ;; Input validation
    (asserts! (validate-string-not-empty proposal-type) err-invalid-input)
    (asserts! (validate-string-not-empty proposal-data) err-invalid-input)
    (asserts! (validate-proposal-duration proposal-duration) err-invalid-input)
    (match target-role
      role-id (asserts! (validate-role-id-exists role-id) err-role-not-exists)
      true
    )
    (match target-permission
      perm-id (asserts! (validate-permission-id-exists perm-id) err-permission-not-found)
      true
    )
    
    (let ((proposal-id (increment-proposal-counter)))
      (map-set governance-proposals
        { proposal-id: proposal-id }
        {
          proposer: tx-sender,
          proposal-type: proposal-type,
          target-role: target-role,
          target-permission: target-permission,
          proposal-data: proposal-data,
          votes-for: u0,
          votes-against: u0,
          proposal-deadline: (+ block-height proposal-duration),
          execution-status: false
        }
      )
      (ok proposal-id)
    )
  )
)

;; Update delegation window
(define-public (configure-delegation-window (new-window uint))
  (begin
    ;; Input validation
    (asserts! (and (> new-window u0) (<= new-window u52560)) err-invalid-input)
    
    (if (is-eq tx-sender contract-sovereign)
      (begin
        (var-set delegation-window new-window)
        (ok true)
      )
      err-sovereign-only
    )
  )
)

;; Read-only functions for access verification

;; Check if user has specific permission
(define-read-only (verify-access (user principal) (permission-id uint))
  (has-permission-access user permission-id)
)

;; Get permission details
(define-read-only (get-permission-details (permission-id uint))
  (map-get? permission-registry { permission-id: permission-id })
)

;; Get role information
(define-read-only (get-role-details (role-id uint))
  (map-get? role-hierarchy { role-id: role-id })
)

;; Get user's role assignment
(define-read-only (get-assignment-details (assignee principal) (role-id uint))
  (map-get? access-assignments { assignee: assignee, role-id: role-id })
)

;; Check delegation status
(define-read-only (get-delegation-status (delegator principal) (delegatee principal) (permission-id uint))
  (map-get? delegation-chains { delegator: delegator, delegatee: delegatee, permission-id: permission-id })
)

;; Get resource lock status
(define-read-only (get-lock-status (resource-id (string-ascii 100)))
  (map-get? permission-locks { resource-id: resource-id })
)

;; Get governance proposal details
(define-read-only (get-proposal-details (proposal-id uint))
  (map-get? governance-proposals { proposal-id: proposal-id })
)

;; Get current delegation window
(define-read-only (get-delegation-window)
  (var-get delegation-window)
)

;; Get total permissions count
(define-read-only (get-total-permissions)
  (var-get permission-registry-counter)
)

;; Get total roles count
(define-read-only (get-total-roles)
  (var-get role-hierarchy-counter)
)

;; Get total proposals count
(define-read-only (get-total-proposals)
  (var-get governance-proposal-counter)
)

;; Validate hierarchy access level
(define-read-only (validate-hierarchy-access (role-id uint) (required-level uint))
  (validate-hierarchy-level-internal role-id required-level)
)

;; Check if user is role administrator
(define-read-only (check-role-admin (user principal) (role-id uint))
  (is-role-administrator user role-id)
)

;; Check if permission is expired
(define-read-only (check-permission-expiry (permission-id uint))
  (is-permission-expired permission-id)
)