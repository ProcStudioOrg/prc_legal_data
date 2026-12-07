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
        hours = params.fetch(:hours, CnaLookup::DEFAULT_LEASE_HOURS).to_f
        hours = hours.clamp(0.25, CnaLookup::MAX_LEASE_HOURS)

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
          unless VALID_STATES.include?(state) && number&.positive? && CnaLookup::RESULT_STATUSES.include?(status)
            return bad_request("results[#{i}] inválido: precisa de state válido, number > 0 e status #{CnaLookup::RESULT_STATUSES.join('/')}")
          end

          scraped_at = item[:scraped_at].present? ? Time.zone.parse(item[:scraped_at].to_s) : nil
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
        if list.empty? || list.size > CnaLookup::MAX_NUMBERS || list.any? { |n| n.nil? || n <= 0 }
          bad_request("numbers deve ter de 1 a #{CnaLookup::MAX_NUMBERS} inteiros positivos")
          return nil
        end
        list
      end

      def bad_request(message)
        render json: { error: message, request_id: RequestStore.store[:request_id] }, status: :bad_request
      end
    end
  end
end
