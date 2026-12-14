# Linha de base da base de conhecimento (09/12/2026) — cria conta e agente novos no banco local de teste e semeia uma
# base DO SISTEMA pelo caminho real dela em produção, e imprime o id do agente. A IA paga (embedding) é da chave gravada
# pelo rodar.sh.
#   script/rag_placar/ambiente.sh runner script/rag_placar/semear_base_do_sistema.rb guia <guia-produto.md>
#   script/rag_placar/ambiente.sh runner script/rag_placar/semear_base_do_sistema.rb contratado/<modelo>
# - guia: o Guia da Plataforma (`Guide::Seed#ensure_knowledge`, um trecho por fluxo `### `). O arquivo é o da camada da
#   conta (lib/operator_guide/pacotes/seguros/corretora/guia-produto.md nas corretoras do Hub2You).
# - contratado/<modelo>: a base oficial do agente contratado (`Contratados::Base.semear!`, um trecho por bloco `### `),
#   num agente com a marca do modelo e a instrução do modelo, como o `Contratar` cria.
# Diferenças de harness (não mudam o trecho nem o vetor): a camada do Guia vem do argumento, em vez do segmento da
# conta; e o contratado semeia com a chave da instalação (a de teste), porque `Base.semear!` exige a chave da própria
# conta (`source: :hook`), que a conta da rodada não tem.
abort 'Só em teste' unless Rails.env.test?

base, arquivo = ARGV
abort 'uso: semear_base_do_sistema.rb guia <guia-produto.md> | contratado/<modelo>' if base.blank?

conta = Account.create!(name: "Placar #{base} #{Time.current.to_i}")
Autonomia::Agents::Fase2.ligar!(conta)
# As mesmas flags de RAG e da resposta do ingerir.rb (FLAGS_DE_PRODUCAO), mais RAG_FLAGS. A busca híbrida é ligada e
# desligada pelo medir_base_do_sistema.rb, para medir as duas.
flags = [Autonomia::Agents::BuscaHibrida::FLAG, 'rag_corte_por_estrutura', 'agente_material_primeiro', 'agente_usa_o_trecho'] +
        ENV.fetch('RAG_FLAGS', '').split(',').map(&:strip).reject(&:empty?)
conta.enable_features(*flags.uniq)
conta.save!

if base == 'guia'
  abort "arquivo não encontrado: #{arquivo}" unless arquivo && File.file?(arquivo)
  caminho = Pathname(File.expand_path(arquivo))
  Autonomia::Guide::Seed.define_singleton_method(:kb_path_for) { |_account| caminho }
  semeador = Autonomia::Guide::Seed.new(conta)
  agente = semeador.send(:create_guide_agent)
  semeador.send(:ensure_knowledge, agente)
elsif base.start_with?('contratado/')
  chave = base.delete_prefix('contratado/')
  modelo = Autonomia::Agents::Contratados::MODELOS.fetch(chave)
  marca = { 'modelo' => chave, 'nome_agente' => 'Bia', 'nome_corretora' => 'Corretora Placar', 'sobre_corretora' => '',
            Autonomia::Agents::Contratados::Contratar::COMPORTAMENTO => Autonomia::Agents::Contratados::Contratar::COMPORTAMENTO_PADRAO }
  agente = Autonomia::Agents::Agent.new(
    account: conta, name: 'Bia', agent_type: modelo[:agent_type], status: :active, mode: :guided,
    config: { Autonomia::Agents::Contratados::MARCA => marca, 'with_knowledge' => true }.merge(modelo[:conversa])
  )
  agente.instruction = Autonomia::Agents::Contratados::Instrucao.renderizar(agente)
  agente.save!
  Autonomia::Agents::Contratados::Base.define_singleton_method(:chave_da_conta) do |account|
    Crm::Ai::CredentialResolver.new(account: account).resolve
  end
  resultado = Autonomia::Agents::Contratados::Base.semear!(agente)
  abort "semeadura não aconteceu: #{resultado}" unless resultado == true
else
  abort "base desconhecida: #{base}"
end

trechos = agente.knowledge_entries.ready.count
abort 'nenhum trecho semeado' if trechos.zero?
puts({ agente: agente.id, base: base, trechos: trechos }.to_json)
