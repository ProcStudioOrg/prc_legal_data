# Registro compartilhado das consultas ao CNA entre os celulares (gap, novas,
# pendentes). Feito para poucas requisições: uma reserva de lote por dia e um
# envio de resultados em lote. Ver CnaLookup.
module Api
  module V1
    class CnaLookupsController < ApplicationController
      include ApiAuthentication

      VALID_STATES = Api::V1::LawyersController::VALID_STATES

      before_action :authorize_write!, only: %i[lease report]

      # POST /api/v1/cna_lookups/lease
      # { worker, front?, state, numbers: [..], hours? }
      def lease
        worker = worker_param or return
        state = state_param(params[:state]) or return
        numbers = numbers_param(params[:numbers]) or return
        hours = hours_param or return

        render json: CnaLookup.lease!(state: state, numbers: numbers, worker: worker,
                                      front: front_param, hours: hours)
      end

      # POST /api/v1/cna_lookups/report
      # { worker, front?, results: [{ state, number, status, scraped_at?, front? }] }
      def report
        worker = worker_param or return
        raw = params[:results]
        unless raw.is_a?(Array) && raw.size.between?(1, CnaLookup::MAX_RESULTS)
          return bad_request("results deve ser uma lista de 1 a #{CnaLookup::MAX_RESULTS} itens")
        end

        results = []
        raw.each_with_index do |item, i|
          item = item.respond_to?(:permit) ? item.permit(:state, :number, :status, :scraped_at, :front) : {}
          state = item[:state].to_s.upcase
          number = Integer(item[:number].to_s, exception: false)
          status = item[:status].to_s
          unless VALID_STATES.include?(state) && valid_number?(number) && CnaLookup::RESULT_STATUSES.include?(status)
            return bad_request("results[#{i}] inválido: precisa de state válido, number de 1 a #{CnaLookup::MAX_NUMBER} e status #{CnaLookup::RESULT_STATUSES.join('/')}")
          end

          scraped_at = nil
          if item[:scraped_at].present?
            scraped_at = Time.zone.parse(item[:scraped_at].to_s)
            raise ArgumentError if scraped_at.nil?
          end
          results << { state: state, number: number, status: status, scraped_at: scraped_at,
                       front: item[:front].presence&.to_s&.first(32) }
        rescue ArgumentError
          return bad_request("results[#{i}].scraped_at inválido")
        end

        render json: CnaLookup.report!(worker: worker, front: front_param, results: results)
      end

      # GET /api/v1/cna_lookups/summary?state=PR
      def summary
        state = params[:state].present? ? (state_param(params[:state]) or return) : nil
        render json: { state: state, rows: CnaLookup.summary(state: state) }
      end

      private

      def worker_param
        worker = params[:worker].to_s.strip
        return worker if worker.match?(/\A[\w.\-:]{1,64}\z/)

        bad_request("worker obrigatório (até 64 caracteres: letras, números, . _ - :)")
        nil
      end

      def front_param
        params[:front].presence&.to_s&.first(32)
      end

      def state_param(value)
        state = value.to_s.upcase
        return state if VALID_STATES.include?(state)

        bad_request("Estado inválido. Estados válidos: #{VALID_STATES.join(', ')}")
        nil
      end

      def numbers_param(value)
        list = Array(value).map { |n| Integer(n.to_s, exception: false) }
        if list.empty? || list.size > CnaLookup::MAX_NUMBERS || list.any? { |n| !valid_number?(n) }
          bad_request("numbers deve ter de 1 a #{CnaLookup::MAX_NUMBERS} inteiros entre 1 e #{CnaLookup::MAX_NUMBER}")
          return nil
        end
        list
      end

      def valid_number?(number)
        number.is_a?(Integer) && number.between?(1, CnaLookup::MAX_NUMBER)
      end

      # Horas da reserva: número positivo, limitado a 15 min..MAX_LEASE_HOURS.
      def hours_param
        return CnaLookup::DEFAULT_LEASE_HOURS unless params.key?(:hours)

        raw = params[:hours]
        hours = raw.is_a?(Numeric) || raw.is_a?(String) ? Float(raw.to_s, exception: false) : nil
        if hours.nil? || !hours.finite? || hours <= 0
          bad_request("hours deve ser um número positivo (até #{CnaLookup::MAX_LEASE_HOURS})")
          return nil
        end
        hours.clamp(0.25, CnaLookup::MAX_LEASE_HOURS)
      end

      def bad_request(message)
        render json: { error: message, request_id: RequestStore.store[:request_id] }, status: :bad_request
      end
    end
  end
end
