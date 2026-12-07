# Registro compartilhado das consultas ao CNA: uma linha por inscrição (UF +
# número). Os celulares reservam lotes e devolvem resultados em lote, para
# que duas máquinas nunca consultem o mesmo número.
class CreateCnaLookups < ActiveRecord::Migration[8.1]
  def change
    create_table :cna_lookups do |t|
      t.string :state, limit: 2, null: false
      t.bigint :number, null: false
      t.string :status, null: false
      t.string :worker, null: false
      t.string :front
      t.datetime :lease_expires_at
      t.datetime :scraped_at
      t.timestamps
    end

    add_index :cna_lookups, [ :state, :number ], unique: true
    add_index :cna_lookups, [ :state, :status ]
  end
end
