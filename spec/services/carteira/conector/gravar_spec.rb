require 'rails_helper'

# E7 (#2900) — a busca no Agger vira seguros na carteira: pelo gravador único, com a referência do registro, sem
# duplicar quando busca de novo, com o endosso atualizando o mesmo seguro e a renovação feita fora do sistema fechando o
# card da anterior. A pessoa é achada pelo documento, nunca pelo nome. Tudo fictício, com o conector de mentira.
RSpec.describe Carteira::Conector::Gravar, :aggregate_failures do
  include ActiveJob::TestHelper

  # Meio-dia em São Paulo.
  let(:agora) { Time.utc(2026, 11, 12, 15) }
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  # O começo da vigência que o conector de mentira põe em todos os registros (parte do começo do mês, que não anda dia a
  # dia: o mesmo registro buscado amanhã tem as mesmas datas).
  let(:comeco) { agora.to_date.beginning_of_month.prev_year + 40 }

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  before do
    travel_to(agora)
    enable_test_encryption!
    sem_pergunta_paga_do_ramo
    conectar_agger!(account)
  end

  def buscar_e_trazer
    leitura = andar_a_busca(Carteira::Conector::Sincronizar.primeira(account, user: admin))
    Carteira::Conector::Trazer.new(leitura).call
    gravar_a_busca(leitura)
  end

  # Um registro fictício do conector, no formato que o Http entrega.
  def registro(ref:, inicio:, numero: '2001', endosso: nil, premio: 240_000)
    { 'ref' => ref, 'numero' => numero, 'seguradora' => 'Seguradora Azul (exemplo)', 'ramo' => 'Automóvel',
      'inicio_vigencia' => inicio.iso8601, 'fim_vigencia' => (inicio + 1.year).iso8601, 'premio_centavos' => premio,
      'segurado' => { 'nome' => 'Pessoa Exemplo Cinco', 'documento' => '10020030088', 'email' => nil }, 'item' => 'Carro de exemplo',
      'endosso' => endosso, 'parcelas' => nil, 'pdf_ref' => nil }
  end

  # Uma busca de todo dia que já leu estes registros, na ordem dada, pronta para gravar.
  def busca_com(*registros)
    leitura = create(:carteira_leitura, account: account, origem: 'conector', estado: 'trazendo', totais: { 'diaria' => 1 })
    Carteira::Conector::Pedido.criar!(leitura, desde: comeco, ate: agora.to_date)
    Carteira::Conector::Ler.new(leitura).pagina(registros)
    Carteira::Conector::Ler.new(leitura).tipos!
    leitura
  end

  def dono_com_documento(nome, documento, **dados)
    create(:contact, account: account, name: nome, **dados).tap do |pessoa|
      Relacionamentos::Documentos.new(account).guardar(pessoa, documento)
    end
  end

  it 'traz pelo gravador único, com a referência, e a conta fecha com o total do conector' do
    leitura = buscar_e_trazer

    apolices = Carteira::Apolice.where(account_id: account.id)
    expect(apolices.count).to eq(3)
    expect(apolices.pluck(:origem).uniq).to eq(['conector'])
    expect(apolices.pluck(:origem_ref)).to match_array(%w[mock-ref-1 mock-ref-2 mock-ref-4])
    expect(leitura).to have_attributes(estado: 'trazida')
    expect(leitura.totais.values_at('seguros', 'pessoas', 'pessoas_novas', 'nao_entraram')).to eq([3, 3, 3, 0])
    itens = leitura.itens.where.not(estado: 'pedido')
    # A apólice e o endosso dela são um seguro só: o endosso, mais novo, é o que entra; a apólice fica `repetido`.
    expect(itens.where(estado: %w[trazido repetido]).count + itens.where(estado: 'falhou').count + leitura.totais['ignorados'])
      .to eq(leitura.totais['total'])
    expect(Carteira::Conector::Conferir.new(leitura).call).to include(seguros: 3, repetidos: 1, ignorados: 1, total: 6)
    expect(apolices.find_by(origem_ref: 'mock-ref-1').eventos.order(:id).first.tipo).to eq('chegou_agger')
  end

  it 'o endosso atualiza o mesmo seguro, e a pessoa nasce sem telefone' do
    buscar_e_trazer

    seguro = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'mock-ref-1')
    expect(seguro.valor_centavos).to eq(260_000)
    expect(seguro.contact).to have_attributes(name: 'Pessoa Exemplo Um', email: 'pessoa.um@exemplo.test', phone_number: nil)
  end

  it 'buscar de novo nunca duplica seguro nem pessoa' do
    buscar_e_trazer
    travel(1.day)

    expect do
      diaria = andar_a_busca(Carteira::Conector::Sincronizar.diaria(account))
      gravar_a_busca(diaria)
    end.not_to(change { [Carteira::Apolice.where(account_id: account.id).count, account.contacts.count] })
  end

  it 'liga a busca de todo dia na primeira busca trazida e põe os PDFs na fila só com o id' do
    expect { buscar_e_trazer }.to have_enqueued_job(Carteira::Conector::PdfsJob).with(kind_of(Integer))
    expect(Carteira::Conector::BuscaDiaria.new(account).ligada?).to be(true)
  end

  it 'acha a pessoa pelo documento, nunca pelo nome, e não dá à pessoa nova o e-mail que já é de outra' do
    ja_estava = dono_com_documento('Nome Diferente Exemplo', '40050060007')
    create(:contact, account: account, name: 'Pessoa Exemplo Quatro')
    create(:contact, account: account, name: 'Outra Pessoa Exemplo', email: 'pessoa.um@exemplo.test')

    buscar_e_trazer

    expect(Carteira::Apolice.find_by!(origem_ref: 'mock-ref-2').contact).to eq(ja_estava)
    expect(Carteira::Apolice.find_by!(origem_ref: 'mock-ref-4').contact.name).to eq('Pessoa Exemplo Quatro')
    expect(account.contacts.where(name: 'Pessoa Exemplo Quatro').count).to eq(2)
    expect(Carteira::Apolice.find_by!(origem_ref: 'mock-ref-1').contact.email).to be_nil
  end

  it 'a renovação feita fora do sistema se liga à anterior e fecha o card de renovação dela' do
    pessoa = dono_com_documento('Pessoa Exemplo Dois', '40050060007')
    anterior = criar_apolice(pessoa, seguradora: 'Seguradora Antiga Exemplo', numero: 'AN-000001', tipo: 'residencial',
                                     ramo_original: 'Residencial', inicio_vigencia: comeco - 365, fim_vigencia: comeco)
    card = por_em_renovacao(anterior, escolher_funil_de_renovacao(account, user: admin))

    buscar_e_trazer

    nova = Carteira::Apolice.find_by!(origem_ref: 'mock-ref-2')
    expect(nova.apolice_anterior).to eq(anterior)
    expect(card.reload.status).to eq('won')
    expect(anterior.reload.renovado_em).to be_present
  end

  it 'o registro sem documento e sem seguro guardado não entra, e os outros seguem' do
    leitura = andar_a_busca(Carteira::Conector::Sincronizar.primeira(account, user: admin))
    item = leitura.itens.where(estado: 'lido').order(:posicao).last
    item.update!(campos: item.campos.except('segurado_documento'))
    Carteira::Conector::Trazer.new(leitura).call
    gravar_a_busca(leitura)

    expect(item.reload.estado).to eq('nao_entrou')
    expect(leitura.reload.totais).to include('motivo_sem_pessoa' => 1, 'nao_entraram' => 1, 'seguros' => 2)
    # E7.6 — a tela do fim diz por quê: o andamento abre o `naoEntraram` pelo motivo, e a soma fecha.
    expect(Carteira::Trazer::Pdfs::Andamento.new(leitura).call)
      .to include(naoEntraram: 1, naoEntraramPorque: { semDocumento: 1, dadosErrados: 0, conferir: 0, outros: 0 })
  end

  # E7.6 (#2900) — o que bate com um seguro que já está na carteira (de outra pessoa, com o mesmo número ou sem como saber
  # qual termo é) buscar de novo não resolve: fica à parte do que sobra, que buscar de novo pode resolver.
  it 'o andamento separa o que é conferir na carteira do que buscar de novo resolve, e a soma fecha' do
    totais = { 'nao_entraram' => 6, 'motivo_sem_pessoa' => 1, 'motivo_invalido' => 1, 'motivo_apolice_de_outra_pessoa' => 1,
               'motivo_termo_ambiguo' => 1, 'motivo_apolice_repetida' => 1, 'motivo_falha' => 1 }
    leitura = create(:carteira_leitura, account: account, origem: 'conector', estado: 'trazida', confirmada_em: Time.current,
                                        totais: totais)

    porque = Carteira::Trazer::Pdfs::Andamento.new(leitura).call[:naoEntraramPorque]
    expect(porque).to eq(semDocumento: 1, dadosErrados: 1, conferir: 3, outros: 1)
    expect(porque.values.sum).to eq(6)
  end

  # E7.6 (#2900) — a prova real: o Agger mandou o começo da vigência depois do fim. O Conferir prometia o seguro e o
  # gravador o recusava (Carteira::Apolice). Agora ele não dá para trazer desde a leitura, como o sem data.
  it 'o registro que começa depois de terminar não dá para trazer, e o que tem as datas certas segue' do
    inicio = comeco + 10
    invertido = registro(ref: 'exemplo-invertido', inicio: inicio).merge('fim_vigencia' => (inicio - 1).iso8601)
    mesmo_dia = registro(ref: 'exemplo-mesmo-dia', inicio: inicio, numero: '2002').merge('fim_vigencia' => inicio.iso8601)
    leitura = busca_com(invertido, mesmo_dia)

    expect(leitura.itens.where(estado: 'falhou').map { |item| item.campos['ref'] }).to eq(['exemplo-invertido'])
    expect(leitura.itens.where(estado: 'lido').map { |item| item.campos['ref'] }).to eq(['exemplo-mesmo-dia'])
  end

  it 'desfazer a busca tira os seguros e as pessoas que ela trouxe e em que ninguém mexeu' do
    leitura = buscar_e_trazer

    Carteira::Trazer::Pdfs::Desfazer.new(leitura, quem: admin).pedir
    perform_enqueued_jobs(only: Carteira::DesfazerPdfsJob)

    expect(leitura.reload.estado).to eq('desfeita')
    expect(Carteira::Apolice.where(account_id: account.id).count).to eq(0)
    expect(account.contacts.count).to eq(0)
  end

  # G1 do #3030: o registro que não muda nada não se liga ao seguro, e a busca do dia seguinte não segura o Desfazer.
  it 'desfazer a busca do dia D depois da busca do dia D+1 tira o seguro que só D criou' do
    dia_d = gravar_a_busca(andar_a_busca(Carteira::Conector::Sincronizar.diaria(account)))
    expect(dia_d.totais['seguros']).to eq(3)
    travel(1.day)

    dia_seguinte = gravar_a_busca(andar_a_busca(Carteira::Conector::Sincronizar.diaria(account)))
    expect(dia_seguinte.itens.where(estado: 'igual').count).to eq(3)
    expect(dia_seguinte.itens.where.not(apolice_id: nil)).to be_empty
    expect(dia_seguinte.totais['seguros']).to eq(0)
    expect(Carteira::Conector::Historico.new(Carteira::Leitura.do_conector.where(account_id: account.id)).call.pluck(:id)).to eq([dia_d.id])

    Carteira::Trazer::Pdfs::Desfazer.new(dia_d, quem: admin).pedir
    perform_enqueued_jobs(only: Carteira::DesfazerPdfsJob)

    expect(dia_d.reload.estado).to eq('desfeita')
    expect(Carteira::Apolice.where(account_id: account.id).count).to eq(0)
  end

  # G2 do #3030: o seguro que veio pela planilha, de uma pessoa sem documento guardado.
  it 'a carteira vinda da planilha: o mesmo seguro não cria pessoa nem seguro em dobro, não é recusado, e o documento fica guardado' do
    pessoa = create(:contact, account: account, name: 'Nome Na Planilha Exemplo')
    da_planilha = criar_apolice(pessoa, seguradora: 'Seguradora Verde (exemplo)', numero: '1002', tipo: 'residencial', origem: 'planilha',
                                        inicio_vigencia: comeco, fim_vigencia: comeco + 1.year)
    leitura = andar_a_busca(Carteira::Conector::Sincronizar.primeira(account, user: admin))
    expect(Carteira::Conector::Conferir.new(leitura).call).to include(seguros: 3, jaNaCarteira: 1, pessoasNovas: 2)

    Carteira::Conector::Trazer.new(leitura).call
    gravar_a_busca(leitura)

    expect(Carteira::Apolice.where(account_id: account.id).count).to eq(3)
    expect(da_planilha.reload).to have_attributes(origem: 'conector', origem_ref: 'mock-ref-2', contact_id: pessoa.id,
                                                  dono_documento: '40050060007')
    expect(account.contacts.where(name: 'Pessoa Exemplo Dois')).to be_empty
    expect(leitura.reload.totais).not_to include('motivo_apolice_de_outra_pessoa', 'motivo_termo_ambiguo')
    expect(Relacionamentos::Documentos.new(account).donos('40050060007')).to eq([pessoa])
  end

  # #4066
  it 'o seguro que chegou à ficha só pelo e-mail não dá o CPF dele a ela, e a renovação dele nasce com a mesma dúvida' do
    pessoa = create(:contact, account: account, name: 'Pessoa Exemplo Seis', phone_number: '+5511900000066')
    velho_comeca = agora.to_date - 300
    velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'planilha', origem_ref: 'ref-email',
                                  inicio_vigencia: velho_comeca, fim_vigencia: velho_comeca + 1.year)
    velho.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: velho_comeca)))
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: velho_comeca + 1.year)))

    expect(velho.reload.dono_documento).to eq('10020030088')
    expect(Relacionamentos::Documentos.new(account).ler(pessoa)).to be_nil
    novo = Carteira::Apolice.find_by!(account_id: account.id, inicio_vigencia: velho_comeca + 1.year)
    expect(novo.contact).to eq(pessoa)
    a_mao = Carteira::Renovacao::ApoliceNova.new(novo, { tipo: 'auto', seguradora: 'Seguradora Exemplo', numero: 'EX-000099',
                                                         termina: (novo.fim_vigencia + 1.year).iso8601 }, user: admin).call
    expect(Carteira::SoPeloEmail.dos(Carteira::Apolice.where(account_id: account.id))).to contain_exactly(velho, novo, a_mao)
  end

  it 'outro seguro do mesmo CPF vai para a mesma ficha, sem criar outra pessoa, e em dúvida, mesmo com o primeiro confirmado' do
    pessoa = create(:contact, account: account, name: 'Pessoa Exemplo Seis', phone_number: '+5511900000066')
    comecou = agora.to_date - 300
    velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'planilha', origem_ref: 'ref-email',
                                  inicio_vigencia: comecou, fim_vigencia: comecou + 1.year)
    velho.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: comecou)))
    igual = Carteira::Guardar::Resultado.new(apolice: velho, situacao: Carteira::Guardar::IGUAL)
    Carteira::SoPeloEmail.conferir(igual, fonte: create(:carteira_leitura, account: account), telefone: pessoa.phone_number)
    outro = registro(ref: 'ref-outro', inicio: comecou + 10, numero: '2002')

    expect { gravar_a_busca(busca_com(outro)) }.not_to change(Contact, :count)

    novo = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-outro')
    expect(novo.contact).to eq(pessoa)
    expect(Relacionamentos::Documentos.new(account).ler(pessoa)).to be_nil
    expect(Carteira::SoPeloEmail.dos(Carteira::Apolice.where(account_id: account.id))).to contain_exactly(novo)
  end

  # #4148
  it 'o seguro do mesmo CPF guardado por PDF, sem o CPF na ficha, também leva à mesma ficha, sem dúvida' do
    pessoa = create(:contact, account: account, name: 'Pessoa Exemplo Cinco')
    criar_apolice(pessoa, numero: 'EX-DO-PDF', origem: 'pdf', dono_documento: '10020030088')
    outro = registro(ref: 'ref-outro', inicio: agora.to_date - 10, numero: '2002')

    expect { gravar_a_busca(busca_com(outro)) }.not_to change(Contact, :count)

    novo = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-outro')
    expect(novo.contact).to eq(pessoa)
    expect(Carteira::SoPeloEmail.dos(Carteira::Apolice.where(id: novo.id))).to be_empty
  end

  it 'a busca que só troca o CPF do seguro guarda o de antes, e o Desfazer o devolve' do
    um = registro(ref: 'ref-um', inicio: agora.to_date - 10)
    gravar_a_busca(busca_com(um))
    seguro = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-um')
    travel(1.day)
    outra_busca = busca_com(um.merge('segurado' => um['segurado'].merge('documento' => '40050060007')))
    gravar_a_busca(outra_busca)

    expect(seguro.reload.dono_documento).to eq('40050060007')
    volta = Carteira::Trazer::Pdfs::SegurosDoLote.new(outra_busca.reload).volta(seguro)
    expect(volta).to eq(colunas: { dono_documento: '10020030088' }, tirar_pdf: false)
    expect(outra_busca.totais).to include('seguros' => 1, 'iguais' => 1)
  end

  it 'a busca que mudou o dono depois segura o Desfazer da que só tinha completado o seguro' do
    um = registro(ref: 'ref-um', inicio: agora.to_date - 10)
    gravar_a_busca(busca_com(um))
    seguro = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-um')
    seguro.update!(dono_documento: nil)
    travel(1.day)
    a_que_completou = busca_com(um)
    gravar_a_busca(a_que_completou)
    travel(1.day)
    gravar_a_busca(busca_com(um.merge('segurado' => um['segurado'].merge('documento' => '40050060007'))))

    expect(Carteira::Trazer::Pdfs::SegurosDoLote.new(a_que_completou.reload).volta(seguro.reload)).to be_nil
  end

  it 'a busca que diz pela primeira vez de quem é o seguro também se desfaz, e não segura o Desfazer de quem o criou' do
    um = registro(ref: 'ref-um', inicio: agora.to_date - 10)
    primeira = busca_com(um)
    gravar_a_busca(primeira)
    seguro = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-um')
    seguro.update!(dono_documento: nil)
    travel(1.day)
    outra_busca = busca_com(um)
    gravar_a_busca(outra_busca)

    expect(seguro.reload.dono_documento).to eq('10020030088')
    expect(outra_busca.reload.totais).to include('iguais' => 1)
    lote = Carteira::Trazer::Pdfs::SegurosDoLote
    expect(lote.new(outra_busca).volta(seguro)).to eq(colunas: { dono_documento: nil }, tirar_pdf: false)
    expect(lote.new(primeira.reload).sai?(seguro)).to be(true)
  end

  it 'a renovação do confirmado, com outra referência e outro número, segue a marca dele' do
    pessoa = create(:contact, account: account, phone_number: '+5511900000066')
    lote = create(:carteira_leitura, account: account)
    comecou = agora.to_date - 300
    velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'planilha', origem_ref: 'ref-email',
                                  inicio_vigencia: comecou, fim_vigencia: comecou + 1.year)
    velho.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: comecou)))
    igual = Carteira::Guardar::Resultado.new(apolice: velho, situacao: Carteira::Guardar::IGUAL)
    Carteira::SoPeloEmail.conferir(igual, fonte: lote, telefone: pessoa.phone_number)

    gravar_a_busca(busca_com(registro(ref: 'ref-nova', inicio: comecou + 1.year, numero: '3003')))

    nova = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-nova')
    expect(nova).to have_attributes(contact_id: pessoa.id, apolice_anterior_id: velho.id)
    da_conta = Carteira::Apolice.where(account_id: account.id)
    expect(Carteira::SoPeloEmail.dos(da_conta)).to be_empty
    Carteira::SoPeloEmail.desfazer(lote)
    expect(Carteira::SoPeloEmail.dos(da_conta)).to contain_exactly(velho, nova)
  end

  # #4148
  it 'a renovação do seguro que o cliente já vê, numa ficha com apelido, também aparece para ele' do
    pessoa = create(:contact, account: account, name: 'Cinquinho', phone_number: '+5511900000066')
    comecou = agora.to_date - 300
    velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'pdf', dono_documento: '10020030088',
                                  inicio_vigencia: comecou, fim_vigencia: comecou + 1.year)
    gravar_a_busca(busca_com(registro(ref: 'ref-nova', inicio: comecou + 1.year, numero: '3003')))

    nova = Carteira::Apolice.find_by!(account_id: account.id, origem_ref: 'ref-nova')
    expect(nova).to have_attributes(contact_id: pessoa.id, apolice_anterior_id: velho.id)
    expect(Carteira::SoPeloEmail.dos(Carteira::Apolice.where(account_id: account.id))).to be_empty
  end

  it 'e também quando só se liga ao confirmado no fim da busca' do
    pessoa = create(:contact, account: account, phone_number: '+5511900000066')
    lote = create(:carteira_leitura, account: account)
    comecos = [agora.to_date - 320, agora.to_date - 300]
    velhos = comecos.each_with_index.map do |comecou, i|
      velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: "200#{i}", origem: 'planilha', origem_ref: "ref-#{i}",
                                    inicio_vigencia: comecou, fim_vigencia: comecou + 1.year)
      velho.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
      gravar_a_busca(busca_com(registro(ref: "ref-#{i}", inicio: comecou, numero: "200#{i}")))
      igual = Carteira::Guardar::Resultado.new(apolice: velho, situacao: Carteira::Guardar::IGUAL)
      Carteira::SoPeloEmail.conferir(igual, fonte: lote, telefone: pessoa.phone_number)
      velho
    end

    # A primeira tem duas anteriores possíveis; a segunda, só a mais nova, e aí sobra uma para a primeira.
    novas = [registro(ref: 'nova-0', inicio: velhos.first.fim_vigencia + 9, numero: '3000'),
             registro(ref: 'nova-1', inicio: velhos.last.fim_vigencia + 15, numero: '3001')]
    gravar_a_busca(busca_com(*novas))

    da_conta = Carteira::Apolice.where(account_id: account.id)
    expect(da_conta.where(origem_ref: %w[nova-0 nova-1]).order(:origem_ref).pluck(:apolice_anterior_id)).to eq(velhos.map(&:id))
    expect(Carteira::SoPeloEmail.dos(da_conta)).to be_empty
  end

  it 'confirmado por uma lista, o CPF continua fora da ficha, e desfeita a lista a dúvida volta também para a renovação' do
    pessoa = create(:contact, account: account, phone_number: '+5511900000066')
    lote = create(:carteira_leitura, account: account)
    velho_comeca = agora.to_date - 300
    velho = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'planilha', origem_ref: 'ref-email',
                                  inicio_vigencia: velho_comeca, fim_vigencia: velho_comeca + 1.year)
    velho.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    igual = Carteira::Guardar::Resultado.new(apolice: velho, situacao: Carteira::Guardar::IGUAL)
    Carteira::SoPeloEmail.conferir(igual, fonte: lote, telefone: pessoa.phone_number)
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: velho_comeca)))
    gravar_a_busca(busca_com(registro(ref: 'ref-email', inicio: velho_comeca + 1.year)))

    da_conta = Carteira::Apolice.where(account_id: account.id)
    expect(Relacionamentos::Documentos.new(account).ler(pessoa)).to be_nil
    expect(Carteira::SoPeloEmail.dos(da_conta)).to be_empty
    Carteira::SoPeloEmail.desfazer(lote)
    expect(Carteira::SoPeloEmail.dos(da_conta).count).to eq(2)
  end

  it 'o CNPJ do seguro que chegou só pelo e-mail fica na empresa, e não na pessoa' do
    pessoa = create(:contact, account: account, phone_number: '+5511900000066')
    empresa = create(:company, account: account, name: 'Oficina Exemplo')
    comecou = agora.to_date - 300
    seguro = criar_apolice(pessoa, seguradora: 'Seguradora Azul (exemplo)', numero: '2001', origem: 'planilha', origem_ref: 'ref-empresa',
                                   company: empresa, inicio_vigencia: comecou, fim_vigencia: comecou + 1.year)
    seguro.eventos.create!(tipo: 'chegou_planilha', quando: Time.current, valores: { Carteira::SoPeloEmail::CHAVE => true })
    da_empresa = { 'nome' => 'Oficina Exemplo', 'documento' => '11222333000181', 'email' => nil }
    gravar_a_busca(busca_com(registro(ref: 'ref-empresa', inicio: comecou).merge('segurado' => da_empresa)))

    documentos = Relacionamentos::Documentos.new(account)
    expect(documentos.ler(empresa)&.valor).to eq('11222333000181')
    expect(documentos.ler(pessoa, tipo: Relacionamentos::NumeroDeDocumento::CNPJ)).to be_nil
  end

  # G3 do #3030: dois termos da mesma apólice, na mesma busca, em ordem inversa.
  it 'o termo velho entra antes do novo: saem ligados, e o velho não fica esperando renovação' do
    velho_comeca = agora.to_date - 300
    leitura = busca_com(registro(ref: 'ref-termos', inicio: velho_comeca + 1.year), registro(ref: 'ref-termos', inicio: velho_comeca))
    gravar_a_busca(leitura)

    velho = Carteira::Apolice.find_by!(account_id: account.id, inicio_vigencia: velho_comeca)
    novo = Carteira::Apolice.find_by!(account_id: account.id, inicio_vigencia: velho_comeca + 1.year)
    expect(novo.apolice_anterior).to eq(velho)
    expect([velho.origem_ref, novo.origem_ref]).to eq([nil, 'ref-termos'])
    expect(velho.reload.renovado_em).to be_present
    expect(velho.crm_card).to be_nil
    expect(Carteira::Renovacao::EntramHoje.new(account, dias_antes: 90).seguros).not_to include(velho)
  end

  it 'o endosso que chega antes da apólice não é sobrescrito por ela' do
    endosso = { 'numero' => '1', 'data' => (comeco + 30).iso8601 }
    leitura = busca_com(registro(ref: 'ref-endosso', inicio: comeco, endosso: endosso, premio: 260_000), registro(ref: 'ref-endosso', inicio: comeco))
    gravar_a_busca(leitura)

    expect(Carteira::Apolice.where(account_id: account.id).sole.valor_centavos).to eq(260_000)
    expect(leitura.itens.where(estado: 'repetido').count).to eq(1)
  end
end
