# Demo do protótipo #3543 (ler as outras páginas do site colado). Só no banco da demo (`bin/demo seed <slug> <este arquivo>`).
# Conta 1 com Agentes e Fase 2 ligados e a agente Bia (id fixo 3543, para o jornadas.json abrir a página dela) com um site
# em cada estado da tela. O backend da leitura das subpáginas ainda não existe: o seed grava direto o que ele vai gravar,
# no formato combinado em app/javascript/dashboard/routes/dashboard/autonomia/agentes/utils/siteLido.js
# (`metadata.site`). Nenhuma chave de IA; nada é lido de verdade (a demo comum não roda o Sidekiq).
abort 'só em development' unless Rails.env.development?
abort 'banco fora do kit' unless ActiveRecord::Base.connection.current_database.start_with?('chatwoot_kitdemo_')

ActiveJob::Base.queue_adapter = :test

conta = Account.find(1)
Autonomia::Agents::Config.enable_for!(conta)
Autonomia::Agents::Fase2.ligar!(conta)
# A hora da nova tentativa sai no fuso da conta (como em Configurações: custom_attributes.timezone, copiado para
# settings.reporting_timezone), igual ao seed da G32.
conta.update!(locale: 'pt_BR', reporting_timezone: 'America/Sao_Paulo')

john = User.find_by!(email: 'john@acme.inc')
bia = Autonomia::Agents::Agent.find_or_initialize_by(id: 3543)
bia.assign_attributes(
  account: conta, name: 'Bia', agent_type: 'support', mode: 'guided', status: 'active', enabled: true, created_by: john,
  tone: 'Simpática e direta.',
  instruction: 'Você é a Bia, da Hub2You. Tira dúvidas sobre os planos, os preços e como contratar.'
)
bia.save!
bia.sources.destroy_all

def pagina(caminho, titulo = nil)
  { 'titulo' => titulo, 'url' => "https://hub2you.ai#{caminho}" }
end

TITULOS = ['Hub2You: atendimento com IA no WhatsApp', 'Planos e preços', 'Como funciona', 'Agentes prontos',
           'Perguntas frequentes', 'Fale com a gente', 'Seguros', 'Imobiliárias', 'Clínicas', 'Cases de clientes',
           'Integrações', 'Segurança e LGPD', 'Blog', 'Trabalhe conosco', 'Parceiros', 'Termos de uso', 'Privacidade',
           'Central de ajuda', 'Novidades', 'Sobre nós'].freeze
CAMINHOS = %w[/ /planos /como-funciona /agentes /faq /contato /seguros /imobiliarias /clinicas /cases /integracoes
              /seguranca /blog /vagas /parceiros /termos /privacidade /ajuda /novidades /sobre].freeze
LIDAS = CAMINHOS.zip(TITULOS).map { |caminho, titulo| pagina(caminho, titulo) }.freeze
# Achadas no sitemap e não abertas: sem título (a tela mostra o caminho).
DE_FORA = %w[/blog/whatsapp-oficial /blog/ia-no-atendimento /blog/funil-de-vendas /blog/lgpd-no-whatsapp
             /blog/chatbot-ou-agente /blog/atendimento-24h /blog/case-corretora /blog/case-clinica /blog/precos-de-ia
             /blog/metricas /blog/whatsapp-business /blog/automacao /blog/vendas-pelo-whatsapp /blog/onboarding]
          .map { |caminho| pagina(caminho) }.freeze

ESTADO = Autonomia::Agents::Source.statuses
def revisado
  { status: ESTADO[:ready], review_status: 'accepted', review_label: 'boa', quality_score: 88, confidence: 'alta',
    review_summary: 'Planos, preços e como contratar.', reviewed_at: 1.hour.ago, synced_at: 1.hour.ago }
end

def site!(agente, endereco, metadata:, **atributos)
  fonte = agente.sources.create!(account: agente.account, source_type: 'link', kind: :knowledge, reference: endereco,
                                 external_link: endereco)
  # Grava o que a leitura gravaria, sem passar pela leitura (que chamaria o site e a IA).
  fonte.update_columns(**atributos, metadata: { 'chunk_count' => 40 }.merge(metadata)) # rubocop:disable Rails/SkipsModelValidations
  fonte
end

# 1. Lendo: "Lendo a página 3 de 20…" (o total é o que vai ser lido). `updated_at` no futuro só para a demo: o servidor só
# manda o progresso enquanto `lendo_agora?` (10 min) e a tela libera "Ler de novo" depois do mesmo teto. O `site` vazio
# (gravado pelo servidor ao criar) faz o nome ser o domínio desde o "Lendo".
site!(bia, 'https://www.lojadamaria.com.br/?utm_source=instagram',
      metadata: { 'progresso' => { 'pagina' => 3, 'total' => 20 }, 'site' => { 'lidas' => [] } },
      status: ESTADO[:processing], review_status: 'needs_review', updated_at: 6.hours.from_now)

# 2. Pronto com 12 páginas: "hub2you.ai · 12 páginas" e "Ver as 12 páginas".
site!(bia, 'https://www.hub2you.ai/planos?utm_source=instagram',
      metadata: { 'site' => { 'lidas' => LIDAS.first(12), 'total' => 12, 'teto' => 20 } }, **revisado)

# 3. Passou do teto: li 20 de 34. Até o backend do #3543, o cartão sai do Material::Problemas pela marca de páginas de fora
# do PDF (texto_alem_do_teto/paginas_total dão lidas 20 e total 34); a tela troca o texto e a ação pelos do site.
site!(bia, 'https://corretoraexemplo.com.br',
      metadata: { 'site' => { 'lidas' => LIDAS, 'de_fora' => DE_FORA, 'total' => 34, 'teto' => 20 },
                  'paginas_de_fora' => { 'texto_alem_do_teto' => 14, 'paginas_total' => 34 } }, **revisado)

# 4. Uma página caiu: sem cartão, o relógio na linha com a hora da nova tentativa (fuso da conta).
site!(bia, 'https://clinicaexemplo.com.br',
      metadata: { 'site' => { 'lidas' => LIDAS.first(11), 'caiu' => [pagina('/contato')], 'total' => 12, 'teto' => 20,
                              'nova_tentativa_em' => 2.hours.from_now.iso8601 } }, **revisado)

# 4b. A nova tentativa também falhou (`desistiu`): a linha perde a promessa e a gaveta mostra o cartão "não abriu de novo",
# com "Contar na conversa" e "Ler de novo". Fica atrás do cartão do teto ("Pular por agora" mostra este).
site!(bia, 'https://academiaexemplo.com.br',
      metadata: { 'site' => { 'lidas' => LIDAS.first(9), 'caiu' => [pagina('/precos', 'Preços e planos')], 'total' => 10,
                              'teto' => 20, 'desistiu' => true } }, **revisado)

# 5. Uma página só: "1 página · só achei esta no site", sem cartão.
site!(bia, 'https://cardapiodojoao.com.br',
      metadata: { 'site' => { 'lidas' => [pagina('/', 'Cardápio do João')], 'total' => 1, 'teto' => 20,
                              'so_achei_esta' => true } }, **revisado)

# 6. Só a página colada (escolhida no "⋯"): o "⋯" oferece "Ler o site todo".
site!(bia, 'https://imobiliariaexemplo.com.br/alugar',
      metadata: { 'site' => { 'lidas' => [pagina('/alugar', 'Imóveis para alugar')], 'total' => 12, 'teto' => 20,
                              'so_a_colada' => true } }, **revisado)

# 7. Site fechado: o cartão de hoje com o texto novo do SITE_FECHADO (sem "copie o texto").
site!(bia, 'https://sitefechado.com.br', metadata: {}, status: ESTADO[:failed], error: 'http_error: 403', review_status: nil)

puts "agentes=#{Autonomia::Agents::Config.enabled?(conta)} fase2=#{Autonomia::Agents::Fase2.ligada?(conta)} " \
     "bia=#{bia.id} sites=#{bia.sources.count} problemas=#{Autonomia::Agents::Material::Problemas.new(bia).lista.size}"
