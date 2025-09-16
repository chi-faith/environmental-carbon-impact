;; EcoChain - Decentralized Carbon Credit & Environmental Impact Platform
;; A comprehensive platform for carbon credit trading, environmental project funding, and impact verification

;; Constants
(define-constant PLATFORM-AUTHORITY tx-sender)
(define-constant ERR-UNAUTHORIZED-ACCESS (err u600))
(define-constant ERR-PROJECT-NOT-FOUND (err u601))
(define-constant ERR-INVALID-CREDIT-AMOUNT (err u602))
(define-constant ERR-INSUFFICIENT-CREDITS (err u603))
(define-constant ERR-PROJECT-NOT-ACTIVE (err u604))
(define-constant ERR-VERIFICATION-PENDING (err u605))
(define-constant ERR-INVALID-PRICE (err u606))
(define-constant ERR-CREDIT-ALREADY-RETIRED (err u607))
(define-constant ERR-PLATFORM-SUSPENDED (err u608))
(define-constant ERR-INVALID-IMPACT-DATA (err u609))
(define-constant ERR-PROJECT-DEADLINE-PASSED (err u610))

;; Platform Configuration
(define-constant VERIFICATION-PERIOD u2160) ;; ~15 days verification period
(define-constant MIN-PROJECT-FUNDING u100000) ;; Minimum project funding required
(define-constant PLATFORM-FEE u300) ;; 3% platform fee (basis points)
(define-constant CREDIT-VALIDITY-PERIOD u52560) ;; ~1 year validity
(define-constant MIN-CREDIT-PRICE u1000) ;; Minimum price per credit
(define-constant MAX-CREDITS-PER-PROJECT u1000000) ;; Maximum credits per project

;; Platform State
(define-data-var total-projects uint u0)
(define-data-var credit-token-counter uint u0)
(define-data-var platform-active bool true)
(define-data-var total-carbon-offset uint u0)
(define-data-var platform-revenue uint u0)

;; Storage Maps
(define-map environmental-projects
    uint
    {
        project-name: (string-ascii 100),
        project-type: (string-ascii 50),
        developer: principal,
        location: (string-ascii 80),
        funding-goal: uint,
        funding-raised: uint,
        carbon-reduction-estimate: uint,
        project-start: uint,
        project-duration: uint,
        verification-status: (string-ascii 20),
        verified-impact: uint,
        active: bool,
        project-description: (string-ascii 300)
    }
)

(define-map carbon-credits
    uint
    {
        project-id: uint,
        owner: principal,
        credit-amount: uint,
        vintage-year: uint,
        price-per-credit: uint,
        issued-at: uint,
        expires-at: uint,
        retired: bool,
        verification-standard: (string-ascii 30),
        credit-metadata: (string-ascii 200)
    }
)

(define-map project-funders
    {project-id: uint, funder: principal}
    {
        amount-funded: uint,
        funding-date: uint,
        expected-credits: uint
    }
)

(define-map impact-verifications principal bool)
(define-map retired-credits
    {owner: principal, retirement-id: uint}
    {
        credit-id: uint,
        retirement-reason: (string-ascii 100),
        retirement-date: uint,
        carbon-amount: uint
    }
)

(define-map marketplace-listings
    uint
    {
        seller: principal,
        credit-id: uint,
        listing-price: uint,
        listed-at: uint,
        active: bool
    }
)

(define-map user-carbon-footprints principal uint)
(define-map project-milestones
    {project-id: uint, milestone-id: uint}
    {
        milestone-description: (string-ascii 150),
        target-date: uint,
        completed: bool,
        verified-impact: uint
    }
)

;; Authorization helpers
(define-private (is-platform-authority)
    (is-eq tx-sender PLATFORM-AUTHORITY)
)

(define-private (is-impact-verifier (verifier principal))
    (default-to false (map-get? impact-verifications verifier))
)

(define-private (calculate-platform-fee (amount uint))
    (/ (* amount PLATFORM-FEE) u10000)
)

;; Platform management
(define-public (toggle-platform (active bool))
    (begin
        (asserts! (is-platform-authority) ERR-UNAUTHORIZED-ACCESS)
        (var-set platform-active active)
        (ok true)
    )
)

(define-public (authorize-impact-verifier (verifier principal) (authorized bool))
    (begin
        (asserts! (is-platform-authority) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (is-eq verifier PLATFORM-AUTHORITY)) ERR-INVALID-IMPACT-DATA)
        (map-set impact-verifications verifier authorized)
        (ok true)
    )
)

;; Environmental project registration
(define-public (register-environmental-project 
    (project-name (string-ascii 100))
    (project-type (string-ascii 50))
    (location (string-ascii 80))
    (funding-goal uint)
    (carbon-reduction-estimate uint)
    (project-duration uint)
    (project-description (string-ascii 300)))
    (begin
        (asserts! (var-get platform-active) ERR-PLATFORM-SUSPENDED)
        (asserts! (>= funding-goal MIN-PROJECT-FUNDING) ERR-INVALID-PRICE)
        (asserts! (> carbon-reduction-estimate u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len project-name) u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len project-type) u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len location) u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (> project-duration u0) ERR-PROJECT-DEADLINE-PASSED)
        (asserts! (> (len project-description) u10) ERR-INVALID-IMPACT-DATA)
        
        (let (
            (project-id (var-get total-projects))
            (validated-name project-name)
            (validated-type project-type)
            (validated-location location)
            (validated-duration project-duration)
            (validated-description project-description)
        )
            (map-set environmental-projects project-id {
                project-name: validated-name,
                project-type: validated-type,
                developer: tx-sender,
                location: validated-location,
                funding-goal: funding-goal,
                funding-raised: u0,
                carbon-reduction-estimate: carbon-reduction-estimate,
                project-start: block-height,
                project-duration: validated-duration,
                verification-status: "pending",
                verified-impact: u0,
                active: true,
                project-description: validated-description
            })
            
            (var-set total-projects (+ project-id u1))
            (ok project-id)
        )
    )
)

;; Fund environmental project
(define-public (fund-project (project-id uint) (funding-amount uint))
    (let (
        (project (unwrap! (map-get? environmental-projects project-id) ERR-PROJECT-NOT-FOUND))
        (current-funding (map-get? project-funders {project-id: project-id, funder: tx-sender}))
        (expected-credits (/ (* funding-amount (get carbon-reduction-estimate project)) 
                            (get funding-goal project)))
    )
        (asserts! (var-get platform-active) ERR-PLATFORM-SUSPENDED)
        (asserts! (get active project) ERR-PROJECT-NOT-ACTIVE)
        (asserts! (> funding-amount u0) ERR-INVALID-PRICE)
        (asserts! (<= (+ (get funding-raised project) funding-amount) 
                     (get funding-goal project)) ERR-INVALID-PRICE)
        
        ;; Record funding
        (map-set project-funders {project-id: project-id, funder: tx-sender}
            (match current-funding
                existing {
                    amount-funded: (+ (get amount-funded existing) funding-amount),
                    funding-date: (get funding-date existing),
                    expected-credits: (+ (get expected-credits existing) expected-credits)
                }
                {
                    amount-funded: funding-amount,
                    funding-date: block-height,
                    expected-credits: expected-credits
                }))
        
        ;; Update project funding
        (map-set environmental-projects project-id
            (merge project {funding-raised: (+ (get funding-raised project) funding-amount)}))
        
        (ok expected-credits)
    )
)

;; Issue carbon credits (verified projects only)
(define-public (issue-carbon-credits 
    (project-id uint) 
    (credit-amount uint) 
    (vintage-year uint)
    (price-per-credit uint)
    (verification-standard (string-ascii 30))
    (credit-metadata (string-ascii 200)))
    (let (
        (project (unwrap! (map-get? environmental-projects project-id) ERR-PROJECT-NOT-FOUND))
        (credit-id (var-get credit-token-counter))
        (validated-vintage vintage-year)
        (validated-standard verification-standard)
        (validated-metadata credit-metadata)
    )
        (asserts! (or (is-platform-authority) (is-impact-verifier tx-sender)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (is-eq (get verification-status project) "verified") ERR-VERIFICATION-PENDING)
        (asserts! (> credit-amount u0) ERR-INVALID-CREDIT-AMOUNT)
        (asserts! (<= credit-amount MAX-CREDITS-PER-PROJECT) ERR-INVALID-CREDIT-AMOUNT)
        (asserts! (>= price-per-credit MIN-CREDIT-PRICE) ERR-INVALID-PRICE)
        (asserts! (>= validated-vintage u2020) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len validated-standard) u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len validated-metadata) u10) ERR-INVALID-IMPACT-DATA)
        
        ;; Create carbon credit token
        (map-set carbon-credits credit-id {
            project-id: project-id,
            owner: (get developer project),
            credit-amount: credit-amount,
            vintage-year: validated-vintage,
            price-per-credit: price-per-credit,
            issued-at: block-height,
            expires-at: (+ block-height CREDIT-VALIDITY-PERIOD),
            retired: false,
            verification-standard: validated-standard,
            credit-metadata: validated-metadata
        })
        
        (var-set credit-token-counter (+ credit-id u1))
        (ok credit-id)
    )
)

;; Verify project impact
(define-public (verify-project-impact (project-id uint) (verified-impact uint))
    (let (
        (project (unwrap! (map-get? environmental-projects project-id) ERR-PROJECT-NOT-FOUND))
        (validated-project-id project-id)
        (validated-impact verified-impact)
    )
        (asserts! (is-impact-verifier tx-sender) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (> validated-impact u0) ERR-INVALID-IMPACT-DATA)
        (asserts! (<= validated-impact (* (get carbon-reduction-estimate project) u2)) ERR-INVALID-IMPACT-DATA)
        
        (map-set environmental-projects validated-project-id
            (merge project {
                verification-status: "verified",
                verified-impact: validated-impact
            }))
        
        (var-set total-carbon-offset (+ (var-get total-carbon-offset) validated-impact))
        (ok true)
    )
)

;; List carbon credits for sale
(define-public (list-credits-for-sale (credit-id uint) (listing-price uint))
    (let (
        (credit (unwrap! (map-get? carbon-credits credit-id) ERR-INVALID-CREDIT-AMOUNT))
        (listing-id credit-id) ;; Simple mapping for this example
    )
        (asserts! (is-eq tx-sender (get owner credit)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (get retired credit)) ERR-CREDIT-ALREADY-RETIRED)
        (asserts! (>= listing-price MIN-CREDIT-PRICE) ERR-INVALID-PRICE)
        (asserts! (> (get expires-at credit) block-height) ERR-CREDIT-ALREADY-RETIRED)
        
        (map-set marketplace-listings listing-id {
            seller: tx-sender,
            credit-id: credit-id,
            listing-price: listing-price,
            listed-at: block-height,
            active: true
        })
        
        (ok listing-id)
    )
)

;; Purchase carbon credits
(define-public (purchase-carbon-credits (listing-id uint))
    (let (
        (listing (unwrap! (map-get? marketplace-listings listing-id) ERR-PROJECT-NOT-FOUND))
        (credit (unwrap! (map-get? carbon-credits (get credit-id listing)) ERR-INVALID-CREDIT-AMOUNT))
        (platform-fee (calculate-platform-fee (get listing-price listing)))
        (seller-amount (- (get listing-price listing) platform-fee))
    )
        (asserts! (var-get platform-active) ERR-PLATFORM-SUSPENDED)
        (asserts! (get active listing) ERR-PROJECT-NOT-ACTIVE)
        (asserts! (not (is-eq tx-sender (get seller listing))) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (get retired credit)) ERR-CREDIT-ALREADY-RETIRED)
        
        ;; Transfer credit ownership
        (map-set carbon-credits (get credit-id listing)
            (merge credit {owner: tx-sender}))
        
        ;; Deactivate listing
        (map-set marketplace-listings listing-id
            (merge listing {active: false}))
        
        ;; Update platform revenue
        (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
        
        (ok true)
    )
)

;; Retire carbon credits (offset carbon footprint)
(define-public (retire-carbon-credits 
    (credit-id uint) 
    (retirement-reason (string-ascii 100)))
    (let (
        (credit (unwrap! (map-get? carbon-credits credit-id) ERR-INVALID-CREDIT-AMOUNT))
        (retirement-id (var-get credit-token-counter)) ;; Simple counter for retirement IDs
        (validated-reason retirement-reason)
    )
        (asserts! (is-eq tx-sender (get owner credit)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (not (get retired credit)) ERR-CREDIT-ALREADY-RETIRED)
        (asserts! (> (get expires-at credit) block-height) ERR-CREDIT-ALREADY-RETIRED)
        (asserts! (> (len validated-reason) u5) ERR-INVALID-IMPACT-DATA)
        
        ;; Mark credit as retired
        (map-set carbon-credits credit-id
            (merge credit {retired: true}))
        
        ;; Record retirement
        (map-set retired-credits {owner: tx-sender, retirement-id: retirement-id} {
            credit-id: credit-id,
            retirement-reason: validated-reason,
            retirement-date: block-height,
            carbon-amount: (get credit-amount credit)
        })
        
        ;; Update user's carbon offset
        (map-set user-carbon-footprints tx-sender
            (+ (default-to u0 (map-get? user-carbon-footprints tx-sender))
               (get credit-amount credit)))
        
        (ok retirement-id)
    )
)

;; Update project milestone
(define-public (update-project-milestone 
    (project-id uint) 
    (milestone-id uint)
    (milestone-description (string-ascii 150))
    (target-date uint)
    (verified-impact uint))
    (let (
        (project (unwrap! (map-get? environmental-projects project-id) ERR-PROJECT-NOT-FOUND))
        (validated-milestone-id milestone-id)
        (validated-description milestone-description)
        (validated-target-date target-date)
        (validated-impact verified-impact)
    )
        (asserts! (is-eq tx-sender (get developer project)) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (< milestone-id u100) ERR-INVALID-IMPACT-DATA)
        (asserts! (> (len validated-description) u10) ERR-INVALID-IMPACT-DATA)
        (asserts! (> validated-target-date block-height) ERR-PROJECT-DEADLINE-PASSED)
        (asserts! (<= validated-impact (get carbon-reduction-estimate project)) ERR-INVALID-IMPACT-DATA)
        
        (map-set project-milestones {project-id: project-id, milestone-id: validated-milestone-id} {
            milestone-description: validated-description,
            target-date: validated-target-date,
            completed: false,
            verified-impact: validated-impact
        })
        
        (ok true)
    )
)

;; Complete project milestone
(define-public (complete-milestone (project-id uint) (milestone-id uint))
    (let (
        (milestone (unwrap! (map-get? project-milestones 
                            {project-id: project-id, milestone-id: milestone-id}) 
                            ERR-PROJECT-NOT-FOUND))
        (project (unwrap! (map-get? environmental-projects project-id) ERR-PROJECT-NOT-FOUND))
        (validated-milestone-id milestone-id)
    )
        (asserts! (or (is-impact-verifier tx-sender) 
                     (is-eq tx-sender (get developer project))) ERR-UNAUTHORIZED-ACCESS)
        (asserts! (< validated-milestone-id u100) ERR-INVALID-IMPACT-DATA)
        (asserts! (not (get completed milestone)) ERR-PROJECT-NOT-ACTIVE)
        
        (map-set project-milestones {project-id: project-id, milestone-id: validated-milestone-id}
            (merge milestone {completed: true}))
        
        (ok true)
    )
)

;; Read-only functions
(define-read-only (get-project-details (project-id uint))
    (map-get? environmental-projects project-id)
)

(define-read-only (get-carbon-credit (credit-id uint))
    (map-get? carbon-credits credit-id)
)

(define-read-only (get-marketplace-listing (listing-id uint))
    (map-get? marketplace-listings listing-id)
)

(define-read-only (get-user-carbon-offset (user principal))
    (default-to u0 (map-get? user-carbon-footprints user))
)

(define-read-only (get-project-funding (project-id uint) (funder principal))
    (map-get? project-funders {project-id: project-id, funder: funder})
)

(define-read-only (get-project-milestone (project-id uint) (milestone-id uint))
    (map-get? project-milestones {project-id: project-id, milestone-id: milestone-id})
)

(define-read-only (get-retirement-record (owner principal) (retirement-id uint))
    (map-get? retired-credits {owner: owner, retirement-id: retirement-id})
)

(define-read-only (calculate-credit-value (credit-amount uint) (price-per-credit uint))
    {
        total-value: (* credit-amount price-per-credit),
        platform-fee: (calculate-platform-fee (* credit-amount price-per-credit)),
        net-value: (- (* credit-amount price-per-credit) 
                     (calculate-platform-fee (* credit-amount price-per-credit)))
    }
)

(define-read-only (get-platform-statistics)
    {
        total-projects: (var-get total-projects),
        total-credits-issued: (var-get credit-token-counter),
        total-carbon-offset: (var-get total-carbon-offset),
        platform-revenue: (var-get platform-revenue),
        platform-active: (var-get platform-active)
    }
)

(define-read-only (is-credit-valid (credit-id uint))
    (match (map-get? carbon-credits credit-id)
        credit (and 
            (not (get retired credit))
            (> (get expires-at credit) block-height))
        false)
)

(define-read-only (get-project-progress (project-id uint))
    (match (map-get? environmental-projects project-id)
        project (let (
            (funding-percentage (if (> (get funding-goal project) u0)
                                  (/ (* (get funding-raised project) u100) 
                                     (get funding-goal project))
                                  u0))
            (time-elapsed (- block-height (get project-start project)))
            (progress-percentage (if (> (get project-duration project) u0)
                                  (/ (* time-elapsed u100) (get project-duration project))
                                  u0))
        )
        (some {
            funding-percentage: funding-percentage,
            progress-percentage: progress-percentage,
            fully-funded: (>= (get funding-raised project) (get funding-goal project)),
            verified: (is-eq (get verification-status project) "verified")
        }))
        none)
)