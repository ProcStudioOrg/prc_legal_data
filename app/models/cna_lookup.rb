# Registro compartilhado das consultas ao CNA (app/site da OAB).
#
# Cada celular reserva um lote de números por dia (`lease!`) e devolve os
# resultados de uma vez (`report!`). O lote vale até `lease_expires_at`; se o
# celular cair, os números voltam a ficar livres sozinhos quando vencer.
#
# Status:
# - leased     reservado por `worker` até `lease_expires_at`
# - found      a ficha existe e foi coletada
# - not_found  o CNA respondeu "nenhum resultado" (abaixo do teto é definitivo)
# - failed     a consulta falhou; o número fica livre para outra reserva
#
# Um advogado com `cna_scraped_at` preenchido também conta como coletado, mesmo
# sem linha aqui (importações anteriores a este registro).
class CnaLookup < ApplicationRecord
  STATUSES = %w[leased found not_found failed].freeze
  DONE = %w[found not_found].freeze
  RESULT_STATUSES = %w[found not_found failed].freeze
  MAX_NUMBERS = 1000
  MAX_RESULTS = 2000
  # Mesmo teto de dígitos de Lawyer.oab_numeric_sql (cabe no bigint).
  MAX_NUMBER = 9_999_999_999
  # Ao deduplicar um lote, o resultado mais forte vence.
  RESULT_RANK = { "found" => 0, "not_found" => 1, "failed" => 2 }.freeze
  DEFAULT_LEASE_HOURS = 14
  MAX_LEASE_HOURS = 72

  validates :state, :number, :status, :worker, presence: true
  validates :status, inclusion: { in: STATUSES }

  # Reserva `numbers` da UF para `worker`. Devolve o que foi concedido, o que já
  # está feito e o que está com outro worker.
  def self.lease!(state:, numbers:, worker:, front: nil, hours: DEFAULT_LEASE_HOURS)
    numbers = numbers.uniq
    now = Time.current
    expires_at = now + hours.hours
    granted = []
    done = { "found" => [], "not_found" => [] }
    held = []

    transaction do
      lock_state!(state)
      rows = where(state: state, number: numbers).index_by(&:number)
      scraped = scraped_numbers(state, numbers)

      numbers.each do |n|
        row = rows[n]
        if row && DONE.include?(row.status)
          done[row.status] << n
        elsif scraped.include?(n)
          done["found"] << n
        elsif row&.status == "leased" && row.worker != worker && row.lease_expires_at&.>(now)
          held << { number: n, worker: row.worker, lease_expires_at: row.lease_expires_at }
        else
          granted << n
        end
      end

      if granted.any?
        upsert_all(
          granted.map do |n|
            { state: state, number: n, status: "leased", worker: worker, front: front,
              lease_expires_at: expires_at, created_at: now, updated_at: now }
          end,
          unique_by: %i[state number],
          update_only: %i[status worker front lease_expires_at]
        )
      end
    end

    { state: state, granted: granted, done: done, held: held, lease_expires_at: expires_at }
  end

  # Grava resultados. `found` nunca é rebaixado para `not_found`; `failed` só
  # libera um número que não está feito nem reservado por outro worker. Número
  # repetido no mesmo lote: fica o resultado mais forte (found > not_found >
  # failed) e os outros vão para `ignored`.
  def self.report!(worker:, results:, front: nil)
    now = Time.current
    recorded = 0
    ignored = []

    results.group_by { |r| r[:state] }.each do |state, items|
      transaction do
        lock_state!(state)
        rows = where(state: state, number: items.map { |r| r[:number] }).index_by(&:number)
        attrs = []
        items.group_by { |r| r[:number] }.each_value do |dups|
          r, *rest = dups.sort_by.with_index { |d, i| [ RESULT_RANK.fetch(d[:status]), i ] }
          rest.each { |d| ignored << { state: state, number: d[:number], reason: "repetido no lote" } }
          row = rows[r[:number]]
          if row&.status == "found" && r[:status] != "found"
            ignored << { state: state, number: r[:number], reason: "já coletado" }
            next
          end
          if r[:status] == "failed" && row && DONE.include?(row.status)
            ignored << { state: state, number: r[:number], reason: "já concluído" }
            next
          end
          if r[:status] == "failed" && row&.status == "leased" && row.worker != worker && row.lease_expires_at&.>(now)
            ignored << { state: state, number: r[:number], reason: "reservado por outro celular" }
            next
          end
          attrs << { state: state, number: r[:number], status: r[:status], worker: worker,
                     front: r[:front] || front, lease_expires_at: nil,
                     scraped_at: r[:scraped_at] || now, created_at: now, updated_at: now }
        end
        next if attrs.empty?

        upsert_all(attrs, unique_by: %i[state number],
                          update_only: %i[status worker front lease_expires_at scraped_at])
        recorded += attrs.size
      end
    end

    { recorded: recorded, ignored: ignored }
  end

  def self.summary(state: nil)
    scope = state ? where(state: state) : all
    now = Time.current
    rows = scope.group(:state, :status, :worker).count
    active = scope.where(status: "leased").where("lease_expires_at > ?", now).group(:state, :worker).count
    rows.map do |(st, status, worker), count|
      entry = { state: st, status: status, worker: worker, count: count }
      entry[:active] = active[[ st, worker ]] || 0 if status == "leased"
      entry
    end.sort_by { |e| [ e[:state], e[:status], e[:worker] ] }
  end

  def self.lock_state!(state)
    connection.execute(sanitize_sql_array([ "SELECT pg_advisory_xact_lock(hashtext(?))", "cna_lookups:#{state}" ]))
  end
  private_class_method :lock_state!

  def self.scraped_numbers(state, numbers)
    Lawyer.where(state: state).where.not(cna_scraped_at: nil)
          .where("#{Lawyer.oab_numeric_sql} IN (?)", numbers)
          .pluck(Arel.sql(Lawyer.oab_numeric_sql)).compact.to_set
  end
  private_class_method :scraped_numbers
end
