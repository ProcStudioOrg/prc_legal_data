# config/routes.rb
Rails.application.routes.draw do
  # Health check (liveness para systemd/nginx)
  get "up", to: "rails/health#show", as: :rails_health_check

  namespace :api do
    namespace :v1 do
      # Versão da API — pública, sem API key
      get "version", to: "version#show"

      # Rotas de advogados
      # Rota batch para scraper
      get 'lawyers', to: 'lawyers#index'
      get 'lawyers/classifier-candidates', to: 'classifier_candidates#index'
      get 'lawyers/crm', to: 'lawyers#crm_index'
      get 'lawyer/:oab', to: 'lawyers#show_by_oab'
      get 'lawyer/:oab/crm', to: 'lawyers#show_crm'
      post 'lawyer/create', to: 'lawyers#create_lawyer'
      post 'lawyer/:oab/update', to: 'lawyers#update_lawyer'
      post 'lawyer/:oab/procstudio-relationship', to: 'lawyers#update_crm'
      post 'lawyer/:oab/crm', to: 'lawyers#update_crm'
      get 'lawyer/:oab/debug', to: 'lawyers#_debug'
      get 'lawyer/state/:state/last', to: 'lawyers#last_oab_by_state'

      # Registro compartilhado das consultas ao CNA (reserva e resultado em lote)
      post 'cna_lookups/lease', to: 'cna_lookups#lease'
      post 'cna_lookups/report', to: 'cna_lookups#report'
      get 'cna_lookups/summary', to: 'cna_lookups#summary'

      # Rotas de sociedades
      post 'society/create', to: 'societies#create_society'
      get 'society/:inscricao', to: 'societies#show'
      post 'society/:inscricao/update', to: 'societies#update_society'
      post 'society/:inscricao/crm', to: 'societies#update_crm'
      delete 'society/:inscricao', to: 'societies#destroy'

      # Receita Federal (dump OpenCNPJ + API pública). `:cnpj` aceita máscara com pontos e hífen
      # (sem barra: o ProcStudio e o FFD mandam 14 caracteres limpos).
      get 'cnpj/:cnpj', to: 'cnpj#show', constraints: { cnpj: /[0-9A-Za-z.\-]+/ }

      namespace :receita do
        get 'companies', to: 'companies#index'
      end

      # Rotas de relações advogado-sociedade
      resources :lawyer_societies, only: [:create, :show, :update, :destroy]

      # Monitoramento DJEN (onboarding de advogados solicitado pelo ProcStudio)
      namespace :djen do
        post 'monitorings', to: 'monitorings#create'
        get 'monitorings/:oab', to: 'monitorings#show'
        delete 'monitorings/:oab', to: 'monitorings#destroy'
      end

    end
  end
end
