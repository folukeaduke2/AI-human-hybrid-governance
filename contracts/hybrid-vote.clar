;; AI-Human Hybrid Governance Smart Contract
;; Coordinate voting between human participants and AI agents
;; Weight decisions based on human values and AI analysis
;; Manage consensus between biological and artificial intelligence

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-proposal-ended (err u104))
(define-constant err-invalid-vote (err u105))
(define-constant err-insufficient-balance (err u106))

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var human-vote-weight uint u60) ;; 60% weight for human votes
(define-data-var ai-vote-weight uint u40) ;; 40% weight for AI votes
(define-data-var min-voting-period uint u1440) ;; 24 hours in blocks (10 min blocks)

;; Data Maps
(define-map proposals
    { proposal-id: uint }
    {
        title: (string-ascii 256),
        description: (string-ascii 1024),
        creator: principal,
        start-height: uint,
        end-height: uint,
        human-yes-votes: uint,
        human-no-votes: uint,
        ai-yes-votes: uint,
        ai-no-votes: uint,
        total-human-voters: uint,
        total-ai-voters: uint,
        executed: bool,
        result: (optional bool)
    }
)

(define-map human-voters
    { voter: principal, proposal-id: uint }
    { vote: bool, timestamp: uint }
)

(define-map ai-agents
    { agent: principal, proposal-id: uint }
    { vote: bool, confidence-score: uint, analysis-hash: (buff 32), timestamp: uint }
)

(define-map registered-humans
    { human: principal }
    { reputation-score: uint, voting-power: uint, registration-height: uint }
)

(define-map registered-ai-agents
    { agent: principal }
    { model-type: (string-ascii 64), reliability-score: uint, analysis-capability: uint, registration-height: uint }
)

(define-map governance-settings
    { setting-name: (string-ascii 32) }
    { value: uint }
)

;; Public Functions

;; Register as human voter
(define-public (register-human)
    (let (
        (caller tx-sender)
    )
        (asserts! (is-none (map-get? registered-humans { human: caller })) err-unauthorized)
        (map-set registered-humans
            { human: caller }
            {
                reputation-score: u100,
                voting-power: u1,
                registration-height: block-height
            }
        )
        (ok true)
    )
)

;; Register as AI agent
(define-public (register-ai-agent (model-type (string-ascii 64)) (analysis-capability uint))
    (let (
        (caller tx-sender)
    )
        (asserts! (is-none (map-get? registered-ai-agents { agent: caller })) err-unauthorized)
        (asserts! (> analysis-capability u0) err-invalid-vote)
        (map-set registered-ai-agents
            { agent: caller }
            {
                model-type: model-type,
                reliability-score: u100,
                analysis-capability: analysis-capability,
                registration-height: block-height
            }
        )
        (ok true)
    )
)

;; Create new proposal
(define-public (create-proposal (title (string-ascii 256)) (description (string-ascii 1024)))
    (let (
        (proposal-id (var-get next-proposal-id))
        (caller tx-sender)
        (voting-period (var-get min-voting-period))
    )
        (asserts! (is-some (map-get? registered-humans { human: caller })) err-unauthorized)
        
        (map-set proposals
            { proposal-id: proposal-id }
            {
                title: title,
                description: description,
                creator: caller,
                start-height: block-height,
                end-height: (+ block-height voting-period),
                human-yes-votes: u0,
                human-no-votes: u0,
                ai-yes-votes: u0,
                ai-no-votes: u0,
                total-human-voters: u0,
                total-ai-voters: u0,
                executed: false,
                result: none
            }
        )
        
        (var-set next-proposal-id (+ proposal-id u1))
        (ok proposal-id)
    )
)

;; Human voting function
(define-public (vote-human (proposal-id uint) (vote bool))
    (let (
        (caller tx-sender)
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
        (human-data (unwrap! (map-get? registered-humans { human: caller }) err-unauthorized))
    )
        ;; Validate voting conditions
        (asserts! (is-none (map-get? human-voters { voter: caller, proposal-id: proposal-id })) err-already-voted)
        (asserts! (< block-height (get end-height proposal-data)) err-proposal-ended)
        
        ;; Record vote
        (map-set human-voters
            { voter: caller, proposal-id: proposal-id }
            { vote: vote, timestamp: block-height }
        )
        
        ;; Update proposal vote counts
        (map-set proposals
            { proposal-id: proposal-id }
            (merge proposal-data {
                human-yes-votes: (if vote (+ (get human-yes-votes proposal-data) (get voting-power human-data)) (get human-yes-votes proposal-data)),
                human-no-votes: (if vote (get human-no-votes proposal-data) (+ (get human-no-votes proposal-data) (get voting-power human-data))),
                total-human-voters: (+ (get total-human-voters proposal-data) u1)
            })
        )
        
        (ok true)
    )
)

;; AI agent voting function with analysis
(define-public (vote-ai (proposal-id uint) (vote bool) (confidence-score uint) (analysis-hash (buff 32)))
    (let (
        (caller tx-sender)
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
        (ai-data (unwrap! (map-get? registered-ai-agents { agent: caller }) err-unauthorized))
    )
        ;; Validate voting conditions
        (asserts! (is-none (map-get? ai-agents { agent: caller, proposal-id: proposal-id })) err-already-voted)
        (asserts! (< block-height (get end-height proposal-data)) err-proposal-ended)
        (asserts! (and (>= confidence-score u1) (<= confidence-score u100)) err-invalid-vote)
        
        ;; Record AI vote with analysis
        (map-set ai-agents
            { agent: caller, proposal-id: proposal-id }
            {
                vote: vote,
                confidence-score: confidence-score,
                analysis-hash: analysis-hash,
                timestamp: block-height
            }
        )
        
        ;; Calculate weighted vote based on confidence and reliability
        (let (
            (weighted-vote (/ (* confidence-score (get reliability-score ai-data)) u100))
        )
            (map-set proposals
                { proposal-id: proposal-id }
                (merge proposal-data {
                    ai-yes-votes: (if vote (+ (get ai-yes-votes proposal-data) weighted-vote) (get ai-yes-votes proposal-data)),
                    ai-no-votes: (if vote (get ai-no-votes proposal-data) (+ (get ai-no-votes proposal-data) weighted-vote)),
                    total-ai-voters: (+ (get total-ai-voters proposal-data) u1)
                })
            )
        )
        
        (ok true)
    )
)

;; Execute proposal and determine result
(define-public (execute-proposal (proposal-id uint))
    (let (
        (proposal-data (unwrap! (map-get? proposals { proposal-id: proposal-id }) err-not-found))
        (human-weight (var-get human-vote-weight))
        (ai-weight (var-get ai-vote-weight))
    )
        ;; Check if voting period has ended
        (asserts! (>= block-height (get end-height proposal-data)) err-proposal-ended)
        (asserts! (not (get executed proposal-data)) err-unauthorized)
        
        ;; Calculate weighted results
        (let (
            (total-human-yes (get human-yes-votes proposal-data))
            (total-human-no (get human-no-votes proposal-data))
            (total-ai-yes (get ai-yes-votes proposal-data))
            (total-ai-no (get ai-no-votes proposal-data))
            
            (weighted-human-yes (/ (* total-human-yes human-weight) u100))
            (weighted-human-no (/ (* total-human-no human-weight) u100))
            (weighted-ai-yes (/ (* total-ai-yes ai-weight) u100))
            (weighted-ai-no (/ (* total-ai-no ai-weight) u100))
            
            (total-yes (+ weighted-human-yes weighted-ai-yes))
            (total-no (+ weighted-human-no weighted-ai-no))
            
            (result (> total-yes total-no))
        )
            (map-set proposals
                { proposal-id: proposal-id }
                (merge proposal-data {
                    executed: true,
                    result: (some result)
                })
            )
            
            (ok result)
        )
    )
)

;; Update vote weights (admin only)
(define-public (update-vote-weights (new-human-weight uint) (new-ai-weight uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (is-eq (+ new-human-weight new-ai-weight) u100) err-invalid-vote)
        
        (var-set human-vote-weight new-human-weight)
        (var-set ai-vote-weight new-ai-weight)
        (ok true)
    )
)

;; Update reputation score (admin only)
(define-public (update-reputation (human principal) (new-score uint))
    (let (
        (human-data (unwrap! (map-get? registered-humans { human: human }) err-not-found))
    )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= new-score u200) err-invalid-vote)
        
        (map-set registered-humans
            { human: human }
            (merge human-data { reputation-score: new-score })
        )
        (ok true)
    )
)

;; Read-only functions

;; Get proposal details
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals { proposal-id: proposal-id })
)

;; Get human voter registration
(define-read-only (get-human-registration (human principal))
    (map-get? registered-humans { human: human })
)

;; Get AI agent registration
(define-read-only (get-ai-registration (agent principal))
    (map-get? registered-ai-agents { agent: agent })
)

;; Get human vote for specific proposal
(define-read-only (get-human-vote (voter principal) (proposal-id uint))
    (map-get? human-voters { voter: voter, proposal-id: proposal-id })
)

;; Get AI vote for specific proposal
(define-read-only (get-ai-vote (agent principal) (proposal-id uint))
    (map-get? ai-agents { agent: agent, proposal-id: proposal-id })
)

;; Get current voting weights
(define-read-only (get-voting-weights)
    {
        human-weight: (var-get human-vote-weight),
        ai-weight: (var-get ai-vote-weight)
    }
)

;; Get next proposal ID
(define-read-only (get-next-proposal-id)
    (var-get next-proposal-id)
)

;; Calculate proposal results (even if not executed)
(define-read-only (calculate-proposal-result (proposal-id uint))
    (match (map-get? proposals { proposal-id: proposal-id })
        proposal-data
        (let (
            (human-weight (var-get human-vote-weight))
            (ai-weight (var-get ai-vote-weight))
            (total-human-yes (get human-yes-votes proposal-data))
            (total-human-no (get human-no-votes proposal-data))
            (total-ai-yes (get ai-yes-votes proposal-data))
            (total-ai-no (get ai-no-votes proposal-data))
            
            (weighted-human-yes (/ (* total-human-yes human-weight) u100))
            (weighted-human-no (/ (* total-human-no human-weight) u100))
            (weighted-ai-yes (/ (* total-ai-yes ai-weight) u100))
            (weighted-ai-no (/ (* total-ai-no ai-weight) u100))
            
            (total-yes (+ weighted-human-yes weighted-ai-yes))
            (total-no (+ weighted-human-no weighted-ai-no))
        )
            (some {
                result: (> total-yes total-no),
                total-yes: total-yes,
                total-no: total-no,
                human-contribution: {
                    yes: weighted-human-yes,
                    no: weighted-human-no
                },
                ai-contribution: {
                    yes: weighted-ai-yes,
                    no: weighted-ai-no
                }
            })
        )
        none
    )
)


;; title: hybrid-vote
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

