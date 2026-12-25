require 'rails_helper'

# #4066 — o toque da corretora no PDF que está diferente do cadastro, e o desfazer. O aviso já está guardado, como a leitura o
# deixa (Carteira::Coberturas::Ler). Nada aqui chama a IA. Tudo fictício.
RSpec.describe Carteira::Pdf::Conferencia, :aggregate_failures do
  let(:agora) { Time.utc(2026, 11, 12, 15) }
  let(:account) { conta_com_carteira(reporting_timezone: 'America/Sao_Paulo', locale: 'pt_BR') }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:marina) { create(:contact, account: account, name: 'Marina Exemplo') }
  let(:apolice) do
    guardar_pdf_na(criar_apolice(marina, numero: 'EX-000111', tipo: 'auto', inicio_vigencia: Date.new(2025, 12, 2),
                                         fim_vigencia: Date.new(2026, 12, 2), dono_documento: '12345678909'))
  end
  let(:igual) do
    { 'caso' => 'igual', 'numero' => 'EX-000999', 'inicio_vigencia' => '2025-12-02', 'fim_vigencia' => '2026-12-20', 'segurado' => 'Marina Exemplo' }
  end
  let(:renovacao) do
    { 'caso' => 'renovacao', 'numero' => 'EX-000222', 'inicio_vigencia' => '2026-12-02', 'fim_vigencia' => '2027-12-02',
      'segurado' => 'Marina Exemplo', 'seguradora' => 'Outra Seguradora Exemplo', 'valor_centavos' => 365_050 }
  end

  around { |example| with_modified_env(CRM_KANBAN_ENABLED: 'true') { example.run } }

  before do
    travel_to(agora)
    allow(Carteira::Coberturas).to receive_messages(liberada?: true, confere?: true)
  end

  def avisar(aviso)
    Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.a_conferir(apolice.pdf.blob_id, aviso))
  end

  # A versão que a tela recebeu com o aviso, antes ou depois do toque. Sem nenhum, a de um que já não vale.
  def versao
    guardado = apolice.reload.coberturas.to_h
    aviso = guardado['diferente'] || guardado.dig('conferido', 'aviso')
    aviso ? described_class.versao(apolice, aviso) : 'versao-antiga'
  end

  def usar(o_que, versao: self.versao, seguro: apolice)
    described_class.new(seguro, user: user).usar(o_que, versao: versao) { |_card| nil }
  end

  # O "Desfazer" manda a versão do último toque.
  def desfazer(versao: self.versao, seguro: apolice)
    described_class.new(seguro, user: user).desfazer(versao: versao)
  end

  def recusa
    yield
    nil
  rescue CustomExceptions::CarteiraRecusa => e
    e.codigo
  end

  def cadastro
    apolice.reload.slice(:numero, :numero_chave, :inicio_vigencia, :fim_vigencia, :corrigido_a_mao, :dono_documento)
  end

  describe 'usar o que está no PDF' do
    let(:igual) { super().merge('mesmo_documento' => true) }

    before { avisar(igual) }

    it 'corrige o cadastro com o que está guardado, protege o que mudou e pede a leitura das coberturas na hora' do
      expect { usar('pdf') }.to have_enqueued_job(Carteira::LerCoberturasJob).with(apolice.id, apolice.pdf.blob_id, agora.to_i)
                                                                             .on_queue('leituras_agora').once

      expect(cadastro).to eq('numero' => 'EX-000999', 'numero_chave' => 'EX000999', 'inicio_vigencia' => Date.new(2025, 12, 2),
                             'fim_vigencia' => Date.new(2026, 12, 20), 'corrigido_a_mao' => %w[numero termina],
                             'dono_documento' => '12345678909')
      expect(apolice.eventos.sole).to have_attributes(
        tipo: 'corrigido', user_id: user.id,
        mudancas: [{ 'campo' => 'numero', 'antes' => 'EX-000111', 'depois' => 'EX-000999' },
                   { 'campo' => 'termina', 'antes' => '2026-12-02', 'depois' => '2026-12-20' }]
      )
      expect(described_class.aviso(apolice)).to be_nil
      expect(Carteira::Coberturas.lidas?(apolice)).to be(false)
    end

    it 'dois toques seguidos: o segundo encontra o PDF já conferido, e nada muda de novo' do
      outra_aba = Carteira::Apolice.find(apolice.id)
      usar('pdf')

      expect(recusa { usar('pdf', seguro: outra_aba) }).to eq('pdf_ja_conferido')
      expect(recusa { usar('cadastro', seguro: outra_aba) }).to eq('pdf_ja_conferido')
      expect(apolice.eventos.count).to eq(1)
    end

    it 'desfeito, o cadastro e o aviso voltam, sem ler de novo; desfazer outra vez não muda nada' do
      apolice.update!(corrigido_a_mao: ['numero'])
      antes = cadastro
      usar('pdf')

      expect { 2.times { desfazer } }.not_to have_enqueued_job

      expect(cadastro).to eq(antes)
      expect(described_class.aviso(apolice)).to eq(igual)
      expect(apolice.eventos.order(:id).pluck(:tipo)).to eq(%w[corrigido corrigido])
      usar('cadastro')
      expect(described_class.aviso(apolice.reload)).to be_nil
    end

    it 'desfeito, o PDF do mesmo carro continua respondendo ao cliente com o que já tinha sido lido' do
      lidas = { 'linhas' => [{ 'nome' => 'Vidros', 'contratada' => true }], 'pagamento' => { 'quantidade' => 10 } }
      do_carro = igual.merge('mesmo_carro' => true)
      %w[pdf cadastro].each do |o_que|
        Carteira::Coberturas.gravar(apolice, **Carteira::Coberturas.a_conferir(apolice.pdf.blob_id, do_carro, lidas))
        usar(o_que)
        desfazer

        expect(apolice.reload.coberturas).to eq(lidas.merge('diferente' => do_carro))
      end
    end

    it 'trocado o número sem saber se o documento é o mesmo, o dono de antes sai, e o PDF é que diz o novo; desfeito, volta o de antes' do
      avisar(igual.except('mesmo_documento'))
      expect { usar('pdf') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).with(apolice.id, apolice.pdf.blob_id)
      expect(cadastro).to include('numero' => 'EX-000999', 'dono_documento' => nil)
      expect(apolice.coberturas.to_json).not_to include('12345678909')
      apolice.update!(dono_documento: '10020030088')
      Carteira::Pdf::Desfazer.dono_lido_no_pdf(apolice)
      expect(apolice.reload.coberturas.to_json).not_to include('10020030088')

      desfazer

      expect(cadastro).to include('numero' => 'EX-000111', 'dono_documento' => '12345678909')
    end

    it 'o dono que chegou de outro lugar depois do toque sai com o número novo, e fica quando o número é o mesmo' do
      avisar(igual.except('mesmo_documento'))
      usar('pdf')
      apolice.reload.update!(dono_documento: '10020030088')
      desfazer
      expect(cadastro).to include('numero' => 'EX-000111', 'dono_documento' => '12345678909')

      avisar({ 'caso' => 'outro', 'numero' => 'EX-000111', 'segurado' => 'Outra Pessoa', 'outro_documento' => true })
      usar('certo')
      apolice.reload.update!(dono_documento: '10020030088')
      desfazer
      expect(cadastro).to include('numero' => 'EX-000111', 'dono_documento' => '10020030088')
    end

    it 'o dono que o número novo ganhou depois não fica no número de antes, mesmo quando o PDF era da mesma pessoa' do
      avisar(igual)
      usar('pdf')
      expect(cadastro).to include('numero' => 'EX-000999', 'dono_documento' => '12345678909')
      apolice.reload.update!(dono_documento: '10020030088')

      desfazer

      expect(cadastro).to include('numero' => 'EX-000111', 'dono_documento' => '12345678909')
    end

    # #4148
    it 'depois de outra pessoa corrigir o número, não há o que desfazer, e o que ela corrigiu fica' do
      usar('pdf')
      do_toque = versao
      Carteira::Corrigir.new(apolice.reload, { 'numero' => 'EX-000555' }, user: user).call

      expect(recusa { desfazer(versao: do_toque) }).to eq('nada_para_desfazer')
      expect(cadastro).to include('numero' => 'EX-000555')
    end

    it 'o seguro sem número que ganha o de outro documento também perde o dono de antes' do
      apolice.update_columns(numero: nil, numero_chave: nil) # rubocop:disable Rails/SkipsModelValidations
      avisar(igual.except('mesmo_documento').merge('outro_documento' => true))
      expect { usar('pdf') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).with(apolice.id, apolice.pdf.blob_id)

      expect(cadastro).to include('numero' => 'EX-000999', 'dono_documento' => nil)
    end

    it 'mudando só a data, o dono fica' do
      avisar(igual.except('mesmo_documento', 'numero'))
      usar('pdf')

      expect(cadastro).to include('fim_vigencia' => Date.new(2026, 12, 20), 'dono_documento' => '12345678909')
    end

    it 'o seguro sem número e sem dono ganha o número, pede o dono ao PDF e, desfeito, volta a não ter nenhum dos dois' do
      apolice.update_columns(numero: nil, numero_chave: nil, dono_documento: nil) # rubocop:disable Rails/SkipsModelValidations
      expect { usar('pdf') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).with(apolice.id, apolice.pdf.blob_id)
      apolice.update!(dono_documento: '12345678909')
      Carteira::Pdf::Desfazer.dono_lido_no_pdf(apolice)

      desfazer

      expect(cadastro).to include('numero' => nil, 'numero_chave' => nil, 'dono_documento' => nil)
    end

    it 'a vigência que terminaria antes de começar é recusada, sem mudar nada' do
      avisar(igual.merge('inicio_vigencia' => nil, 'fim_vigencia' => '2025-01-01'))

      expect(recusa { usar('pdf') }).to eq('termina_antes')
      expect(cadastro).to include('numero' => 'EX-000111', 'corrigido_a_mao' => [])
      expect(described_class.aviso(apolice)).to be_present
    end

    it 'o número que outro seguro ganhou no meio é recusado, e o aviso fica' do
      criar_apolice(marina, numero: 'EX-000999', fim_vigencia: Date.new(2026, 12, 20))

      expect(recusa { usar('pdf') }).to eq('apolice_repetida')
      expect(described_class.aviso(apolice.reload)).to eq(igual)
    end
  end

  it 'manter o cadastro não muda nada nele, pede a leitura, e desfeito devolve o aviso' do
    avisar(renovacao)
    antes = cadastro

    expect { usar('cadastro') }.to have_enqueued_job(Carteira::LerCoberturasJob).once
    expect([cadastro, apolice.eventos.count]).to eq([antes, 0])
    desfazer
    expect(described_class.aviso(apolice.reload)).to eq(renovacao)
  end

  describe 'o PDF está certo' do
    it 'sem mais nada diferente, fica conferido, e a leitura não confere o documento' do
      avisar({ 'caso' => 'outro', 'numero' => 'EX-000111', 'fim_vigencia' => '2026-12-02', 'segurado' => 'Marina S. Exemplo',
               'outro_documento' => true })

      expect { usar('certo') }.to have_enqueued_job(Carteira::LerCoberturasJob).once
      expect(apolice.reload.coberturas['conferido']).to include('usar' => 'certo', 'outro_documento' => true)
      desfazer
      expect(described_class.aviso(apolice.reload)['caso']).to eq('outro')
    end

    it 'com o número deste seguro e outro documento, o dono de antes sai e o PDF diz o novo; desfeito, volta o de antes' do
      avisar({ 'caso' => 'outro', 'numero' => 'EX-000111', 'fim_vigencia' => '2026-12-02', 'segurado' => 'Outra Pessoa', 'outro_documento' => true })
      expect { usar('certo') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).with(apolice.id, apolice.pdf.blob_id).once
      expect(apolice.reload.dono_documento).to be_nil

      apolice.update!(dono_documento: '10020030088')
      Carteira::Pdf::Desfazer.dono_lido_no_pdf(apolice)
      expect(apolice.reload.coberturas).to have_key('conferido')
      desfazer
      expect(apolice.reload.dono_documento).to eq('12345678909')
      expect(described_class.aviso(apolice)['caso']).to eq('outro')
    end

    it 'de outro documento e sem o número, o dono de antes também sai' do
      avisar({ 'caso' => 'outro', 'fim_vigencia' => '2026-12-02', 'segurado' => 'Outra Pessoa', 'outro_documento' => true })
      usar('certo')

      expect(apolice.reload.dono_documento).to be_nil
    end

    it 'manter o cadastro do seguro sem dono pede o dono ao PDF que tem o número dele, e só a esse' do
      apolice.update!(dono_documento: nil)
      avisar(igual.merge('numero' => 'EX-000111'))
      expect { usar('cadastro') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).with(apolice.id, apolice.pdf.blob_id).once

      avisar(igual)
      expect { usar('cadastro') }.not_to have_enqueued_job(Carteira::DonoPeloPdfJob)
    end

    it 'o que sobrou só nas datas, resolvido pelos dois caminhos, também tira o dono de antes' do
      %w[pdf cadastro].each do |o_que|
        apolice.update_columns(dono_documento: nil) # rubocop:disable Rails/SkipsModelValidations
        apolice.update!(dono_documento: '12345678909')
        avisar(igual.merge('numero' => 'EX-000111', 'outro_documento' => true))
        expect { usar(o_que) }.to have_enqueued_job(Carteira::DonoPeloPdfJob).once
        expect(apolice.reload.dono_documento).to be_nil
        desfazer
      end
    end

    it 'com o número ou as datas diferentes, o aviso passa a ser o que sobrou, e o dono do seguro não muda' do
      user # criar a pessoa também enfileira
      avisar(igual.merge('caso' => 'outro', 'outro_documento' => true))
      expect { usar('certo') }.not_to have_enqueued_job
      expect(described_class.aviso(apolice.reload)).to eq(igual.merge('outro_documento' => true))
      expect(recusa { usar('certo') }).to eq('pdf_ja_conferido')

      avisar(renovacao.merge('caso' => 'outro'))
      usar('certo')
      expect(described_class.aviso(apolice.reload)).to eq(renovacao)
      expect(apolice.dono_documento).to eq('12345678909')
    end

    it 'é recusado quando o número já é de outro seguro ou o PDF não é uma apólice' do
      avisar(igual.merge('caso' => 'numero'))
      expect(recusa { usar('certo') }).to eq('apolice_repetida')
      avisar({ 'caso' => 'nao_e_apolice' })
      expect(recusa { usar('certo') }).to eq('nao_e_apolice')

      avisar(igual.merge('caso' => 'outro'))
      criar_apolice(marina, numero: 'EX-000999', fim_vigencia: Date.new(2026, 12, 20))
      expect(recusa { usar('certo') }).to eq('apolice_repetida')
    end
  end

  # #4222
  describe 'dizer que o PDF é a apólice' do
    let(:em_duvida) { { 'caso' => 'nao_e_apolice' } }

    it 'tira o aviso, pede a leitura na hora e não muda o cadastro; desfeito, o aviso volta' do
      avisar(em_duvida)
      antes = [versao, cadastro]

      expect { usar('e_apolice') }.to have_enqueued_job(Carteira::LerCoberturasJob).with(apolice.id, apolice.pdf.blob_id, agora.to_i)
                                                                                   .on_queue('leituras_agora').once
      expect(described_class.aviso(apolice.reload)).to be_nil
      expect(apolice.coberturas).to eq('e_apolice' => { 'aviso' => em_duvida })
      expect(Carteira::DonoPeloPdfJob).not_to have_been_enqueued

      desfazer(versao: antes.first)
      expect([versao, cadastro]).to eq(antes)
      expect(described_class.aviso(apolice)).to eq(em_duvida)
    end

    it 'só serve para o PDF em que ficou essa dúvida' do
      avisar(igual)

      expect(recusa { usar('e_apolice') }).to eq('pdf_ja_conferido')
    end
  end

  describe 'guardar a apólice nova' do
    def nova
      Carteira::Apolice.find_by!(account_id: account.id, numero: 'EX-000222')
    end

    it 'cria o seguro novo com o que o servidor guardou, com o PDF e o dono, e deixa este renovado e sem aviso' do
      avisar(renovacao)
      arquivo = apolice.pdf.blob_id

      expect { usar('apolice_nova') }.to have_enqueued_job(Carteira::LerCoberturasJob).with(kind_of(Integer), arquivo, agora.to_i).once

      expect(nova).to have_attributes(
        apolice_anterior_id: apolice.id, contact_id: marina.id, origem: 'pdf', tipo: 'auto', seguradora: 'Outra Seguradora Exemplo',
        inicio_vigencia: Date.new(2026, 12, 2), fim_vigencia: Date.new(2027, 12, 2), valor_centavos: 365_050, bem: nil,
        dono_documento: '12345678909'
      )
      expect(nova.pdf.blob_id).to eq(arquivo)
      expect(nova.eventos.order(:id).pluck(:tipo)).to eq(%w[apolice_nova pdf_anexado])
      expect(apolice.reload).to have_attributes(renovado_em: agora, coberturas: nil, coberturas_do_pdf: nil, dono_documento: '12345678909',
                                                numero: 'EX-000111')
      expect(apolice.pdf).not_to be_attached
      expect(apolice.eventos.order(:id).pluck(:tipo)).to eq(%w[renovou pdf_tirado])
    end

    it 'a seguradora e o tipo que o PDF não disse são os deste seguro, e o valor sem certeza fica em branco' do
      avisar(renovacao.except('seguradora', 'valor_centavos').merge('tipo' => 'outro'))
      usar('apolice_nova')

      expect(nova).to have_attributes(tipo: 'auto', seguradora: 'Seguradora Exemplo', valor_centavos: nil)
    end

    it 'do PDF com outro documento, a apólice nova nasce sem dono, e quem diz é o PDF' do
      avisar(renovacao.merge('outro_documento' => true))

      expect { usar('apolice_nova') }.to have_enqueued_job(Carteira::DonoPeloPdfJob).once
      expect(nova.dono_documento).to be_nil
    end

    it 'fecha o card da renovação como ganho' do
      card = por_em_renovacao(apolice, escolher_funil_de_renovacao(account, user: user))
      avisar(renovacao)
      usar('apolice_nova')

      expect(card.reload.status).to eq('won')
    end

    it 'dois toques não criam duas apólices, e não há o que desfazer' do
      avisar(renovacao)
      outra_aba = Carteira::Apolice.find(apolice.id)
      usar('apolice_nova')

      expect(recusa { usar('apolice_nova', seguro: outra_aba) }).to eq('pdf_ja_conferido')
      expect(Carteira::Apolice.where(account_id: account.id).count).to eq(2)
      expect(recusa { desfazer }).to eq('nada_para_desfazer')
      expect(recusa { desfazer(seguro: nova) }).to eq('nada_para_desfazer')
    end

    it 'quem pode fechar o card é conferido no card de agora, e a recusa não deixa nada pela metade' do
      card = por_em_renovacao(apolice, escolher_funil_de_renovacao(account, user: user))
      avisar(renovacao)
      da_tela = Carteira::Apolice.includes(:crm_card).find(apolice.id)
      da_tela.crm_card
      card.update!(title: 'Mudou no quadro')
      conferido = nil
      tocar = lambda do
        described_class.new(da_tela, user: user).usar('apolice_nova', versao: versao) do |agora|
          conferido = agora.title
          raise Pundit::NotAuthorizedError
        end
      end

      expect { tocar.call }.to raise_error(Pundit::NotAuthorizedError)
      expect(conferido).to eq('Mudou no quadro')
      expect(Carteira::Apolice.where(account_id: account.id).count).to eq(1)
      expect(card.reload.status).to eq('open')
      expect(apolice.reload).to have_attributes(renovado_em: nil, pdf: be_attached)
      expect(described_class.aviso(apolice)).to eq(renovacao)
    end

    it 'recusada, não deixa nada pela metade' do
      criar_apolice(marina, numero: 'EX-JA', apolice_anterior: apolice)
      avisar(renovacao)

      expect(recusa { usar('apolice_nova') }).to eq('ja_tem_apolice_nova')
      expect(Carteira::Apolice.where(numero: 'EX-000222')).to be_empty
      expect(apolice.reload.pdf).to be_attached
      expect(described_class.aviso(apolice)).to eq(renovacao)
    end
  end

  describe 'o toque de uma tela antiga' do
    it 'não vale para o aviso de outro PDF, nem para outro aviso do mesmo PDF' do
      avisar(igual)
      do_primeiro = versao
      avisar(igual.merge('numero' => 'EX-000888'))
      do_segundo = versao
      guardar_pdf_na(apolice)
      avisar(igual)

      [do_primeiro, do_segundo].each do |antiga|
        expect(recusa { usar('pdf', versao: antiga) }).to eq('pdf_ja_conferido')
        expect(recusa { desfazer(versao: antiga) }).to eq('nada_para_desfazer')
      end
      expect(cadastro).to include('numero' => 'EX-000111')
      expect(described_class.aviso(apolice)).to eq(igual)
    end

    it 'não desfaz o que foi conferido em outro aviso' do
      avisar(igual)
      do_primeiro = versao
      avisar(renovacao)
      usar('cadastro')

      expect(recusa { desfazer(versao: do_primeiro) }).to eq('nada_para_desfazer')
      expect(described_class.aviso(apolice.reload)).to be_nil
    end

    it 'sem a versão, o pedido é inválido' do
      avisar(igual)

      expect(recusa { usar('pdf', versao: nil) }).to eq('pedido_invalido')
      expect(recusa { desfazer(versao: '') }).to eq('pedido_invalido')
    end

    it 'a versão não depende da ordem das chaves, nem mostra o que está no aviso' do
      expect(described_class.versao(apolice, igual)).to eq(described_class.versao(apolice, igual.to_a.reverse.to_h))
      expect(described_class.versao(apolice, igual)).not_to include('EX-000999', 'Marina')
    end
  end

  it 'recusa o que não conhece, o que não é deste aviso e desfazer o que ninguém conferiu' do
    expect(recusa { usar('cadastro') }).to eq('pdf_ja_conferido')
    expect(recusa { desfazer }).to eq('nada_para_desfazer')

    avisar(igual)
    expect(recusa { usar('outra_coisa') }).to eq('pedido_invalido')
    expect(recusa { usar(nil) }).to eq('pedido_invalido')
    expect(recusa { usar('apolice_nova') }).to eq('pdf_ja_conferido')
    expect(recusa { usar('certo') }).to eq('pdf_ja_conferido')
  end

  it 'o seguro cancelado não tem o que conferir' do
    avisar(igual)
    apolice.update!(cancelado_em: agora)

    expect(described_class.aviso(apolice)).to be_nil
  end
end
