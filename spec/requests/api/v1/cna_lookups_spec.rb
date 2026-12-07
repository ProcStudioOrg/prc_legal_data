require 'rails_helper'

RSpec.describe 'CNA lookups (registro compartilhado entre celulares)', type: :request do
  include ActiveSupport::Testing::TimeHelpers
  let(:user) { create(:user) }
  let(:admin_key) { create(:api_key, user: user, role: 'admin', active: true) }
  let(:read_key) { create(:api_key, user: user, role: 'read', active: true) }
  let(:headers) { { 'X-API-KEY' => admin_key.key } }

  def lease(worker:, numbers:, state: 'PR', **extra)
    post '/api/v1/cna_lookups/lease', params: { worker: worker, state: state, numbers: numbers, **extra },
                                      headers: headers, as: :json
    JSON.parse(response.body)
  end

  def report(worker:, results:)
    post '/api/v1/cna_lookups/report', params: { worker: worker, results: results }, headers: headers, as: :json
    JSON.parse(response.body)
  end

  describe 'POST /lease' do
    it 'concede números livres e nega os que estão com outro celular' do
      body = lease(worker: 'debian-moto', numbers: [ 1, 2, 3 ], front: 'gap')
      expect(response).to have_http_status(:ok)
      expect(body['granted']).to eq([ 1, 2, 3 ])

      body = lease(worker: 'debian2-pixel', numbers: [ 2, 3, 4 ])
      expect(body['granted']).to eq([ 4 ])
      expect(body['held'].map { |h| [ h['number'], h['worker'] ] }).to eq([ [ 2, 'debian-moto' ], [ 3, 'debian-moto' ] ])
    end

    it 'o mesmo celular renova a própria reserva' do
      lease(worker: 'debian-moto', numbers: [ 10 ])
      expect(lease(worker: 'debian-moto', numbers: [ 10 ])['granted']).to eq([ 10 ])
    end

    it 'reserva vencida volta a ficar livre' do
      lease(worker: 'debian-moto', numbers: [ 20 ], hours: 1)
      travel_to(2.hours.from_now) do
        expect(lease(worker: 'debian2-pixel', numbers: [ 20 ])['granted']).to eq([ 20 ])
      end
    end

    it 'devolve como feito o que já tem resultado ou ficha CNA importada' do
      report(worker: 'debian-moto', results: [ { state: 'PR', number: 30, status: 'not_found' },
                                              { state: 'PR', number: 31, status: 'found' } ])
      create(:lawyer, oab_id: 'PR_32', oab_number: '32', state: 'PR', cna_scraped_at: Time.current)
      create(:lawyer, oab_id: 'PR_33', oab_number: '33', state: 'PR', cna_scraped_at: nil, discovered_via: 'coadvogado')

      body = lease(worker: 'debian2-pixel', numbers: [ 30, 31, 32, 33 ])
      expect(body['granted']).to eq([ 33 ])
      expect(body['done']).to eq('found' => [ 31, 32 ], 'not_found' => [ 30 ])
    end

    it 'UFs são independentes' do
      lease(worker: 'debian-moto', numbers: [ 40 ], state: 'PR')
      expect(lease(worker: 'debian2-pixel', numbers: [ 40 ], state: 'SP')['granted']).to eq([ 40 ])
    end

    it 'valida entrada e exige key admin' do
      lease(worker: '', numbers: [ 1 ])
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: [ 1 ], state: 'XX')
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: [ 0 ])
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: (1..1001).to_a)
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: [ 10**20 ])
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: [ 1 ], hours: 'abc')
      expect(response).to have_http_status(:bad_request)
      lease(worker: 'x', numbers: [ 1 ], hours: { a: 1 })
      expect(response).to have_http_status(:bad_request)
      expect(CnaLookup.count).to eq(0)

      post '/api/v1/cna_lookups/lease', params: { worker: 'x', state: 'PR', numbers: [ 1 ] },
                                        headers: { 'X-API-KEY' => read_key.key }, as: :json
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'POST /report' do
    it 'grava resultados e libera os que falharam' do
      lease(worker: 'debian-moto', numbers: [ 50, 51, 52 ])
      body = report(worker: 'debian-moto', results: [
        { state: 'PR', number: 50, status: 'found', scraped_at: '2026-12-07T10:00:00-03:00' },
        { state: 'PR', number: 51, status: 'not_found' },
        { state: 'PR', number: 52, status: 'failed' }
      ])
      expect(response).to have_http_status(:ok)
      expect(body['recorded']).to eq(3)
      expect(CnaLookup.find_by(state: 'PR', number: 50)).to have_attributes(status: 'found', lease_expires_at: nil)

      expect(lease(worker: 'debian2-pixel', numbers: [ 50, 51, 52 ])['granted']).to eq([ 52 ])
    end

    it 'aceita resultado sem reserva (carga inicial) e nunca rebaixa um encontrado' do
      report(worker: 'debian2-pixel', results: [ { state: 'SP', number: 60, status: 'found', front: 'newest' } ])
      body = report(worker: 'debian-moto', results: [ { state: 'SP', number: 60, status: 'not_found' },
                                                     { state: 'SP', number: 60, status: 'failed' } ])
      expect(body['recorded']).to eq(0)
      expect(body['ignored'].map { |i| [ i['number'], i['reason'] ] }).to contain_exactly([ 60, 'já coletado' ], [ 60, 'repetido no lote' ])
      expect(CnaLookup.find_by(state: 'SP', number: 60)).to have_attributes(status: 'found', worker: 'debian2-pixel', front: 'newest')
    end

    it 'rejeita item inválido' do
      report(worker: 'x', results: [ { state: 'PR', number: 1, status: 'talvez' } ])
      expect(response).to have_http_status(:bad_request)
      report(worker: 'x', results: [])
      expect(response).to have_http_status(:bad_request)
      report(worker: 'x', results: [ { state: 'PR', number: 10**20, status: 'found' } ])
      expect(response).to have_http_status(:bad_request)
      report(worker: 'x', results: [ { state: 'PR', number: 1, status: 'found', scraped_at: 'abc' } ])
      expect(response).to have_http_status(:bad_request)
      expect(CnaLookup.count).to eq(0)
    end

    it 'número repetido no lote fica com o resultado mais forte' do
      body = report(worker: 'debian-moto', results: [ { state: 'PR', number: 300, status: 'not_found' },
                                                     { state: 'PR', number: 300, status: 'found' },
                                                     { state: 'PR', number: 300, status: 'failed' } ])
      expect(body['recorded']).to eq(1)
      expect(body['ignored'].map { |i| [ i['number'], i['reason'] ] }).to eq([ [ 300, 'repetido no lote' ] ] * 2)
      expect(CnaLookup.find_by(state: 'PR', number: 300).status).to eq('found')
    end

    it 'failed de outro celular não derruba reserva vigente' do
      lease(worker: 'w1', numbers: [ 200 ])
      body = report(worker: 'w2', results: [ { state: 'PR', number: 200, status: 'failed' } ])
      expect(body['ignored'].first).to include('number' => 200, 'reason' => 'reservado por outro celular')
      expect(lease(worker: 'w3', numbers: [ 200 ])['held'].map { |h| h['worker'] }).to eq([ 'w1' ])

      report(worker: 'w1', results: [ { state: 'PR', number: 200, status: 'failed' } ])
      expect(lease(worker: 'w3', numbers: [ 200 ])['granted']).to eq([ 200 ])
    end
  end

  describe 'GET /summary' do
    it 'conta por UF, status e celular, aceitando key read' do
      lease(worker: 'debian-moto', numbers: [ 70, 71 ])
      report(worker: 'debian2-pixel', results: [ { state: 'PR', number: 72, status: 'found' } ])

      get '/api/v1/cna_lookups/summary', params: { state: 'PR' }, headers: { 'X-API-KEY' => read_key.key }
      expect(response).to have_http_status(:ok)
      rows = JSON.parse(response.body)['rows']
      expect(rows).to contain_exactly(
        { 'state' => 'PR', 'status' => 'found', 'worker' => 'debian2-pixel', 'count' => 1 },
        { 'state' => 'PR', 'status' => 'leased', 'worker' => 'debian-moto', 'count' => 2, 'active' => 2 }
      )
    end
  end
end
