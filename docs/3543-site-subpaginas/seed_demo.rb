# Demo do protótipo #3543 (ler as outras páginas do site colado). Só no banco da demo (`bin/demo seed <slug> <este arquivo>`).
# Conta 1 com Agentes e Fase 2 ligados e a agente Bia (id fixo 3543, para o jornadas.json abrir a página dela) com um site
# em cada estado da tela. O seed grava direto o que a leitura do site (Processors::Site) grava, sem ler nada,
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

# Cada site com as próprias páginas e os próprios títulos (o <title> de cada uma, como o servidor lê). Página sem título
# (a de fora, que não foi aberta, e a que não tem <title> nem h1) fica sem: a tela mostra a última parte do endereço como
# está (ajuste 4 do Rodrigo, 10/12/2026).
def paginas(dominio, lista)
  lista.map { |caminho, titulo| { 'titulo' => titulo, 'url' => "https://#{dominio}#{caminho}" } }
end

HUB2YOU = paginas('hub2you.ai', [
                    ['/', 'Hub2You: atendimento com IA no WhatsApp'], ['/planos', 'Planos e preços'],
                    ['/como-funciona', 'Como funciona'], ['/agentes', 'Agentes prontos'], ['/faq', 'Perguntas frequentes'],
                    ['/contato', 'Fale com a gente'], ['/seguros', 'Para corretoras de seguros'], ['/imobiliarias', 'Para imobiliárias'],
                    ['/clinicas', 'Para clínicas'], ['/cases', 'Cases de clientes'], ['/integracoes', 'Integrações'],
                    ['/novidades', nil]
                  ]).freeze
CORRETORA = paginas('corretoraexemplo.com.br', [
                      ['/', 'Corretora Exemplo | Seguros com quem entende'], ['/seguro-auto', 'Seguro auto'],
                      ['/seguro-residencial', 'Seguro residencial'], ['/seguro-de-vida', 'Seguro de vida'],
                      ['/seguro-viagem', 'Seguro viagem'], ['/plano-de-saude', 'Plano de saúde'], ['/consorcio', 'Consórcio'],
                      ['/previdencia', 'Previdência privada'], ['/empresarial', 'Seguro empresarial'], ['/cotacao', 'Cotação online'],
                      ['/duvidas', 'Dúvidas frequentes'], ['/contato', 'Fale com um corretor'], ['/sobre', 'Quem somos'],
                      ['/seguradoras', 'Seguradoras parceiras'], ['/sinistro', 'Sinistro: o que fazer'],
                      ['/depoimentos', 'O que os clientes dizem'], ['/blog', 'Blog da Corretora Exemplo'],
                      ['/trabalhe-conosco', 'Trabalhe conosco'], ['/privacidade', 'Política de privacidade'], ['/termos', 'Termos de uso']
                    ]).freeze
# Achadas no sitemap e não abertas: sem título. Lidas depois, na continuação ("Ler as que faltaram"), ganham o título real.
CORRETORA_DE_FORA_LIDAS = paginas('corretoraexemplo.com.br', [
                                    ['/blog/franquia-do-seguro-auto', 'Franquia do seguro auto'],
                                    ['/blog/carro-reserva', 'Carro reserva: quando você tem direito'],
                                    ['/blog/seguro-para-motorista-de-app', 'Seguro para motorista de aplicativo'],
                                    ['/blog/vistoria-previa', 'Vistoria prévia'], ['/blog/bonus-na-renovacao', 'Bônus na renovação'],
                                    ['/blog/seguro-de-celular', 'Seguro de celular'], ['/blog/assistencia-24h', 'Assistência 24 horas'],
                                    ['/blog/seguro-fianca', 'Seguro fiança'], ['/blog/vida-em-grupo', 'Seguro de vida em grupo'],
                                    ['/blog/portabilidade-de-plano', 'Portabilidade de plano de saúde'],
                                    ['/blog/carencia-do-plano', 'Carência do plano de saúde'],
                                    ['/blog/consorcio-ou-financiamento', 'Consórcio ou financiamento?'],
                                    ['/blog/previdencia-pgbl-ou-vgbl', 'Previdência: PGBL ou VGBL?'],
                                    ['/blog/como-acionar-o-seguro', 'Como acionar o seguro']
                                  ]).freeze
CORRETORA_DE_FORA = CORRETORA_DE_FORA_LIDAS.map { |pagina| pagina.merge('titulo' => nil) }.freeze
CLINICA = paginas('clinicaexemplo.com.br', [
                    ['/', 'Clínica Exemplo | Saúde da família'], ['/especialidades', 'Especialidades'], ['/convenios', 'Convênios aceitos'],
                    ['/exames', 'Exames'], ['/agendar', 'Agende sua consulta'], ['/medicos', 'Nosso corpo clínico'],
                    ['/check-up', 'Check-up completo'], ['/vacinas', 'Vacinas'], ['/unidades', 'Unidades e horários'],
                    ['/duvidas', 'Dúvidas frequentes'], ['/sobre', 'Sobre a clínica']
                  ]).freeze
ACADEMIA = paginas('academiaexemplo.com.br', [
                     ['/', 'Academia Exemplo — treine perto de casa'], ['/modalidades', 'Modalidades'], ['/horarios', 'Horários das aulas'],
                     ['/personal', 'Personal trainer'], ['/avaliacao', 'Avaliação física'], ['/unidades', 'Nossas unidades'],
                     ['/aula-experimental', 'Aula experimental grátis'], ['/regulamento', 'Regulamento'], ['/contato', 'Contato']
                   ]).freeze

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
site!(bia, 'https://www.hub2you.ai/?utm_source=instagram',
      metadata: { 'site' => { 'lidas' => HUB2YOU, 'total' => 12, 'teto' => 20 } }, **revisado)

# 3. Passou do teto: li 20 de 34. O cartão sai do Material::Problemas pela marca de páginas de fora, a mesma do PDF
# (texto_alem_do_teto/paginas_total dão lidas 20 e total 34), que o Processors::Site grava; a tela troca o texto e a ação.
site!(bia, 'https://corretoraexemplo.com.br',
      metadata: { 'site' => { 'lidas' => CORRETORA, 'de_fora' => CORRETORA_DE_FORA, 'total' => 34, 'teto' => 20,
                              'motivo_de_fora' => 'paginas' },
                  'paginas_de_fora' => { 'texto_alem_do_teto' => 14, 'paginas_total' => 34 } }, **revisado)

# 4. Uma página caiu: sem cartão, o relógio na linha com a hora da nova tentativa (fuso da conta).
site!(bia, 'https://clinicaexemplo.com.br',
      metadata: { 'site' => { 'lidas' => CLINICA, 'caiu' => paginas('clinicaexemplo.com.br', [['/contato', nil]]),
                              'total' => 12, 'teto' => 20,
                              'nova_tentativa_em' => 2.hours.from_now.iso8601 } }, **revisado)

# 4a. O site pediu pausa (429 com Retry-After de 10 min): a leitura parou ali, as páginas que faltavam caíram juntas e a
# nova tentativa vem na hora que o site pediu.
DOCES = paginas('docesexemplo.com.br', [
                  ['/', 'Doces Exemplo | Bolos sob encomenda'], ['/cardapio', 'Cardápio'], ['/encomendas', 'Como encomendar'],
                  ['/entrega', 'Entrega e retirada']
                ]).freeze
site!(bia, 'https://docesexemplo.com.br',
      metadata: { 'site' => { 'lidas' => DOCES,
                              'caiu' => paginas('docesexemplo.com.br', %w[/festas /kits /perguntas /contato /sobre]
                                                                          .map { |caminho| [caminho, nil] }),
                              'total' => 9, 'teto' => 20, 'nova_tentativa_em' => 10.minutes.from_now.iso8601 } }, **revisado)

# 4b. A nova tentativa também falhou (`desistiu`): a linha perde a promessa e a gaveta mostra o cartão "não abriu de novo",
# com "Contar na conversa" e "Ler de novo". Fica atrás do cartão do teto ("Pular por agora" mostra este).
site!(bia, 'https://academiaexemplo.com.br',
      metadata: { 'site' => { 'lidas' => ACADEMIA, 'caiu' => paginas('academiaexemplo.com.br', [['/precos', nil]]), 'total' => 10,
                              'teto' => 20, 'desistiu' => true } }, **revisado)

# 5. Uma página só: "1 página · só achei esta no site", sem cartão.
site!(bia, 'https://cardapiodojoao.com.br',
      metadata: { 'site' => { 'lidas' => paginas('cardapiodojoao.com.br', [['/', 'Cardápio do João']]), 'total' => 1, 'teto' => 20,
                              'so_achei_esta' => true } }, **revisado)

# 6. Só a página colada (escolhida no "⋯"): o "⋯" oferece "Ler o site todo".
site!(bia, 'https://imobiliariaexemplo.com.br/alugar',
      metadata: { 'site' => { 'lidas' => paginas('imobiliariaexemplo.com.br', [['/alugar', 'Imóveis para alugar']]),
                              'total' => 12, 'teto' => 20,
                              'so_a_colada' => true } }, **revisado)

# 7. Site fechado na primeira leitura: o nome é o domínio (o servidor grava `site.lidas = []` ao criar) e o texto novo do
# SITE_FECHADO.
SITE_NOVO = { 'site' => { 'lidas' => [] } }.freeze
site!(bia, 'https://www.sitefechado.com.br/contato', metadata: SITE_NOVO, status: ESTADO[:failed], error: 'http_error: 403',
                                                     review_status: nil)

# 8. Endereço que não existe: a linha mostra o endereço inteiro (o erro está no caminho) e "Corrigir o endereço".
site!(bia, 'https://hub2you.ai/planoss', metadata: SITE_NOVO, status: ESTADO[:failed], error: 'http_error: 404',
                                         review_status: nil)

# 9. Outra agente, Leo (id fixo 3544), com a base cheia (30 arquivos e sites): mandar mais um mostra o aviso de lista
# cheia, com o caminho ("Toque em ⋯ ao lado de um deles e em Tirar"). O último criado aparece primeiro: a continuação
# ("corretoraexemplo.com.br · mais 14 páginas", o "Ler as que faltaram" do site de origem) fica no topo.
leo = Autonomia::Agents::Agent.find_or_initialize_by(id: 3544)
leo.assign_attributes(account: conta, name: 'Leo', agent_type: 'support', mode: 'guided', status: 'active', enabled: true,
                      created_by: john, tone: 'Direto.', instruction: 'Você é o Leo, da Corretora Exemplo.')
leo.save!
leo.sources.destroy_all
28.times do |i|
  dominio = format('exemplo%02d.com.br', i + 1)
  site!(leo, "https://#{dominio}", metadata: { 'site' => { 'lidas' => paginas(dominio, [['/', "Exemplo #{i + 1}"]]),
                                                           'total' => 1, 'teto' => 20, 'so_achei_esta' => true } }, **revisado)
end
origem = site!(leo, 'https://corretoraexemplo.com.br',
               metadata: { 'site' => { 'lidas' => CORRETORA, 'de_fora' => CORRETORA_DE_FORA, 'total' => 34, 'teto' => 20,
                                       'motivo_de_fora' => 'paginas' } }, **revisado)
site!(leo, 'https://corretoraexemplo.com.br',
      metadata: { 'site' => { 'lidas' => CORRETORA_DE_FORA_LIDAS, 'total' => 14, 'teto' => 20, 'continua_de' => origem.id } },
      **revisado)

puts "agentes=#{Autonomia::Agents::Config.enabled?(conta)} fase2=#{Autonomia::Agents::Fase2.ligada?(conta)} " \
     "bia=#{bia.id} sites=#{bia.sources.count} problemas=#{Autonomia::Agents::Material::Problemas.new(bia).lista.size} " \
     "leo=#{leo.id} sites_do_leo=#{leo.sources.count}"
