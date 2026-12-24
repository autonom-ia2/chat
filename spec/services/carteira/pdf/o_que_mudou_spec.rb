require 'rails_helper'

# E6.2 (#2899) — "o que mudou" do PDF anexado, e o gravador do anexar. Decisões D1, D2 e D3. Nada aqui chama a IA: o
# item já vem lido, como o Carteira::LerItem o deixa. Tudo fictício.
RSpec.describe Carteira::Pdf::OQueMudou do
  let(:account) { conta_com_carteira }
  let(:user) { create(:user, account: account, role: :administrator) }
  let(:pessoa) { create(:contact, account: account, name: 'Pessoa Exemplo') }
  let(:apolice) do
    criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000111', tipo: 'auto', inicio_vigencia: Date.new(2026, 1, 1),
                          fim_vigencia: Date.new(2027, 1, 1), valor_centavos: 100_000, bem: 'Carro Exemplo')
  end
  let(:leitura) do
    create(:carteira_leitura, account: account, estado: 'lida', totais: { Carteira::Leitura::DO_ANEXAR => 1 })
  end

  def item_lido(campos, duvidas = [])
    item = create(:carteira_leitura_item, leitura: leitura, posicao: 0, estado: 'lido', apolice: apolice, contact: pessoa,
                                          campos: campos, duvidas: duvidas)
    item.pdf.attach(io: StringIO.new('%PDF-1.4 exemplo'), filename: 'pdf-1.pdf', content_type: 'application/pdf', identify: false)
    item
  end

  def mudancas(item)
    described_class.new(apolice, item).call
  end

  def linha(resposta, campo)
    resposta[:mudancas].find { |mudanca| mudanca[:campo] == campo }
  end

  it 'nunca faz do "não achei" uma mudança (D1)' do
    item = item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111' }, %w[fim_vigencia bem valor_centavos])

    expect(mudancas(item)).to eq(outraApolice: false, mudancas: [])
    expect(described_class.new(apolice, item).valores).to eq({})
  end

  it 'marca o campo a confirmar e nunca o traz escolhido (D1)' do
    item = item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'valor_centavos' => 250_000 }, %w[valor_centavos])

    expect(linha(mudancas(item), 'valor')).to include(antes: 1000.0, noPdf: 2500.0, confira: true, usar: false)
  end

  it 'traz escolhida a mudança certa e deixa de fora o campo corrigido à mão (D3)' do
    apolice.update!(corrigido_a_mao: ['bem'])
    item = item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'fim_vigencia' => '2027-02-01', 'bem' => 'Moto' })

    resposta = mudancas(item)
    expect(linha(resposta, 'termina')).to include(antes: '2027-01-01', noPdf: '2027-02-01', usar: true, corrigidoAMao: false)
    expect(linha(resposta, 'bem')).to include(usar: false, corrigidoAMao: true)
  end

  it 'avisa que pode ser outra apólice e não escolhe nada quando o número é outro (D2)' do
    item = item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-999999', 'fim_vigencia' => '2027-02-01' })

    resposta = mudancas(item)
    expect(resposta[:outraApolice]).to be(true)
    expect(resposta[:mudancas].pluck(:usar)).to all(be(false))
    expect(resposta[:mudancas].pluck(:campo)).to include('numero', 'termina')
  end

  # #4066: quem diz se o PDF é deste seguro é o Carteira::Coberturas::Diferenca.
  describe 'na conta que confere o PDF' do
    before { allow(Carteira::Coberturas).to receive(:confere?).and_return(true) }

    it 'o número diferente vem escolhido com a data; o corrigido à mão e o sem certeza, não' do
      apolice.update!(corrigido_a_mao: ['bem'])
      item = item_lido({ 'seguradora' => 'SEGURADORA EXEMPLO', 'numero' => 'EX-000222', 'fim_vigencia' => '2027-02-01', 'bem' => 'Moto',
                         'valor_centavos' => 250_000 }, %w[valor_centavos])

      resposta = mudancas(item)
      expect(resposta[:outraApolice]).to be(false)
      expect(resposta[:mudancas].index_by { |mudanca| mudanca[:campo] }.transform_values { |mudanca| mudanca[:usar] })
        .to include('numero' => true, 'termina' => true, 'bem' => false, 'valor' => false)
    end

    it 'com a seguradora diferente, avisa e não escolhe nada' do
      resposta = mudancas(item_lido({ 'seguradora' => 'Outra Seguradora', 'numero' => 'EX-000111', 'fim_vigencia' => '2027-02-01' }))

      expect(resposta[:outraApolice]).to be(true)
      expect(resposta[:mudancas].pluck(:campo, :usar)).to eq([['seguradora', false], ['termina', false]])
    end
  end

  # E8.1 (#3043): os dados do segurado da cotação aparecem no "o que mudou" como os outros campos.
  describe 'nascimento, sexo, CEP, placa e classe de bônus' do
    let(:do_pdf) do
      { 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'segurado_nascimento' => '1985-03-15', 'segurado_sexo' => 'F',
        'cep' => '12345678', 'placa' => 'EXM0A00', 'bonus_classe' => 5 }
    end

    it 'o que o PDF traz de diferente vem escolhido; o que ele não achou não é mudança' do
      apolice.update!(cep: '12345678', segurado_sexo: 'M')
      item = item_lido(do_pdf.except('placa'))

      resposta = mudancas(item)

      expect(resposta[:mudancas].pluck(:campo)).to eq(%w[nascimento sexo bonus])
      expect(linha(resposta, 'nascimento')).to include(antes: nil, noPdf: '1985-03-15', usar: true)
      expect(linha(resposta, 'bonus')).to include(antes: nil, noPdf: 5, usar: true)
    end

    it 'aceitar grava os escolhidos; a história leva o antes e o depois da placa e do bônus, e do nascimento e do CEP só que mudaram' do
      apolice.update!(cep: '01001000')
      item_lido(do_pdf)

      Carteira::Pdf::Aceitar.new(apolice, user: user).call(leitura.id, %w[nascimento cep placa bonus])

      apolice.reload
      expect(apolice).to have_attributes(segurado_nascimento: '1985-03-15', segurado_sexo: nil, cep: '12345678', placa: 'EXM0A00',
                                         bonus_classe: 5)
      evento = apolice.eventos.find_by(tipo: 'chegou_de_novo_pdf')
      expect(evento.mudancas).to eq([{ 'campo' => 'nascimento', 'antes_vazio' => true }, { 'campo' => 'cep', 'antes_vazio' => false },
                                     { 'campo' => 'placa', 'antes' => nil, 'depois' => 'EXM0A00' },
                                     { 'campo' => 'bonus', 'antes' => nil, 'depois' => 5 }])
      expect(evento.attributes.to_json).not_to include('1985-03-15', '12345678', '01001000')
    end
  end

  describe Carteira::Pdf::Aceitar do
    it 'grava só os campos escolhidos, passa o PDF e mantém o corrigido à mão protegido (D3)' do
      apolice.update!(corrigido_a_mao: ['bem'])
      item = item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'fim_vigencia' => '2027-02-01', 'bem' => 'Moto',
                         'valor_centavos' => 250_000 }, %w[valor_centavos])

      described_class.new(apolice, user: user).call(leitura.id, %w[bem])

      apolice.reload
      expect([apolice.bem, apolice.fim_vigencia, apolice.valor_centavos]).to eq(['Moto', Date.new(2027, 1, 1), 100_000])
      expect(apolice.corrigido_a_mao).to eq(['bem'])
      expect(apolice.pdf).to be_attached
      expect(apolice.eventos.order(:id).pluck(:tipo)).to eq(%w[chegou_de_novo_pdf pdf_anexado])
      expect(Carteira::Leitura.exists?(leitura.id)).to be(false)
      expect(item.class.exists?(item.id)).to be(false)
    end

    it '"Manter como está" guarda só o PDF' do
      item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'fim_vigencia' => '2027-02-01' })

      described_class.new(apolice, user: user).call(leitura.id, [])

      expect(apolice.reload.fim_vigencia).to eq(Date.new(2027, 1, 1))
      expect(apolice.eventos.order(:id).pluck(:tipo)).to eq(%w[pdf_anexado])
    end

    # #4148: a resposta se perdeu no caminho, e a pessoa tocou de novo.
    it 'a mesma leitura guardada outra vez devolve o seguro como ficou; tirado o PDF, ela já não vale' do
      item_lido({ 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'fim_vigencia' => '2027-02-01' })
      2.times { expect(described_class.new(apolice, user: user).call(leitura.id, %w[termina])).to eq(apolice) }

      expect(apolice.reload.fim_vigencia).to eq(Date.new(2027, 2, 1))
      expect(apolice.eventos.order(:id).pluck(:tipo)).to eq(%w[chegou_de_novo_pdf pdf_anexado])
      expect(Carteira::Historia.new(apolice).call.pluck(:valores)).to all(eq({}))

      Carteira::Pdf.new(apolice, user: user).tirar
      expect { described_class.new(apolice, user: user).call(leitura.id, %w[termina]) }
        .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq('leitura_expirou') }
    end

    # #4066: com o agente que conhece o seguro, guardar por aqui vale como conferência.
    describe 'a conferência' do
      let(:do_pdf) do
        { 'seguradora' => 'Seguradora Exemplo', 'numero' => 'EX-000111', 'inicio_vigencia' => '2026-01-01', 'fim_vigencia' => '2027-02-01',
          'segurado_nome' => 'Pessoa Exemplo', 'segurado_documento' => '10020030088' }
      end
      let(:da_renovacao) { do_pdf.merge('inicio_vigencia' => '2027-01-01', 'fim_vigencia' => '2028-01-01') }

      before { allow(Carteira::Coberturas).to receive(:confere?).and_return(true) }

      def guardar(campos, usar = [])
        item_lido(campos)
        described_class.new(apolice, user: user).call(leitura.id, usar)
        apolice.reload
      end

      it 'o que a pessoa deixou diferente fica conferido, e o PDF espera a leitura' do
        expect(guardar(do_pdf)).to have_attributes(coberturas: { 'conferido' => { 'usar' => 'anexar' } }, coberturas_do_pdf: apolice.pdf.blob_id,
                                                   coberturas_pedidas_em: nil, fim_vigencia: Date.new(2027, 1, 1), dono_documento: '10020030088')
      end

      it 'o PDF da renovação não muda campo nem dono, e fica com o aviso' do
        guardar(da_renovacao)

        expect(Carteira::Pdf::Conferencia.aviso(apolice)).to include('caso' => 'renovacao', 'fim_vigencia' => '2028-01-01')
        expect(apolice).to have_attributes(numero: 'EX-000111', fim_vigencia: Date.new(2027, 1, 1), dono_documento: nil)
      end

      it 'o de outro segurado fica com o aviso' do
        guardar(do_pdf.merge('numero' => 'EX-000333', 'segurado_nome' => 'Outra Pessoa'))
        expect(Carteira::Pdf::Conferencia.aviso(apolice)['caso']).to eq('outro')
      end

      # O documento do PDF é comparado com o dono de antes, e não com ele mesmo.
      it 'o PDF com o CPF de outra pessoa não troca o dono, e fica com o aviso' do
        apolice.update!(dono_documento: '12345678909')
        guardar(do_pdf)

        expect(Carteira::Pdf::Conferencia.aviso(apolice)).to include('caso' => 'outro', 'outro_documento' => true)
        expect(apolice.dono_documento).to eq('12345678909')
      end

      it 'aceito também o número dele, o dono de antes sai, e o CPF do PDF não entra' do
        apolice.update!(dono_documento: '12345678909')
        guardar(do_pdf.merge('numero' => 'EX-000333'), %w[numero])

        expect(Carteira::Pdf::Conferencia.aviso(apolice)['caso']).to eq('outro')
        expect(apolice).to have_attributes(numero: 'EX-000333', dono_documento: nil)
      end

      it 'nem quando o fim que está no PDF já é de outro seguro com o mesmo número' do
        apolice.update!(dono_documento: '12345678909')
        criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000111', fim_vigencia: Date.new(2027, 2, 1))
        guardar(do_pdf)

        expect(Carteira::Pdf::Conferencia.aviso(apolice)['caso']).to eq('numero')
        expect(apolice.dono_documento).to eq('12345678909')
      end

      it 'o que tem o número de outro seguro também' do
        criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000333', fim_vigencia: Date.new(2027, 2, 1))
        guardar(do_pdf.merge('numero' => 'EX-000333'))

        expect(Carteira::Pdf::Conferencia.aviso(apolice)['caso']).to eq('numero')
      end

      # O que a tela pergunta antes de guardar: nestes, ela não compara, e o aviso fica com o mesmo caso.
      it 'a leitura diz que fica para conferir nos três casos em que o aviso fica, sem comparar nada' do
        criar_apolice(pessoa, seguradora: 'Seguradora Exemplo', numero: 'EX-000333', fim_vigencia: Date.new(2027, 2, 1))
        { 'renovacao' => da_renovacao, 'numero' => do_pdf.merge('numero' => 'EX-000333'),
          'outro' => do_pdf.merge('segurado_nome' => 'Outra Pessoa') }.each do |caso, campos|
          lida = create(:carteira_leitura, account: account, estado: 'lida', totais: { Carteira::Leitura::DO_ANEXAR => 1 })
          item_lido(campos).update!(leitura: lida)

          expect(Carteira::Pdf::Andamento.new(apolice, lida.id).call)
            .to eq(leituraId: lida.id, estado: 'lido', ficaParaConferir: true, outraApolice: false, mudancas: [])
          described_class.new(apolice, user: user).call(lida.id, [])
          expect(Carteira::Pdf::Conferencia.aviso(apolice.reload)).to include('caso' => caso)
        end
      end

      it 'o PDF deste seguro é comparado, e aceitar o número dele deixa conferido' do
        campos = do_pdf.merge('numero' => 'EX-000222')
        item_lido(campos)
        lido = Carteira::Pdf::Andamento.new(apolice, leitura.id).call

        expect(lido).to include(ficaParaConferir: false, outraApolice: false)
        expect(lido[:mudancas].pluck(:campo, :usar)).to eq([['numero', true], ['termina', true]])
        described_class.new(apolice, user: user).call(leitura.id, %w[numero termina])
        expect(apolice.reload).to have_attributes(numero: 'EX-000222', fim_vigencia: Date.new(2027, 2, 1),
                                                  coberturas: { 'conferido' => { 'usar' => 'anexar' } })
      end

      it 'sem número nem fim no PDF, quem confere é a leitura das coberturas' do
        expect(guardar(do_pdf.except('numero', 'fim_vigencia'))).to have_attributes(coberturas: nil, coberturas_do_pdf: nil)
      end

      it 'na conta que não confere, não há conferência nem aviso, e a leitura compara como sempre' do
        allow(Carteira::Coberturas).to receive(:confere?).and_return(false)
        item_lido(da_renovacao)

        lido = Carteira::Pdf::Andamento.new(apolice, leitura.id).call
        expect(lido).to include(estado: 'lido', ficaParaConferir: false)
        expect(lido[:mudancas].pluck(:campo)).to eq(%w[comeca termina])
        described_class.new(apolice, user: user).call(leitura.id, [])
        expect(apolice.reload.coberturas).to be_nil
      end
    end

    it 'recusa campo que não é da gaveta e leitura de outro seguro' do
      item_lido({ 'seguradora' => 'Seguradora Exemplo' })
      outro = criar_apolice(pessoa, numero: 'EX-000222')

      expect { described_class.new(apolice, user: user).call(leitura.id, %w[origem]) }
        .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq('pedido_invalido') }
      expect { described_class.new(outro, user: user).call(leitura.id, []) }
        .to raise_error(CustomExceptions::CarteiraRecusa) { |erro| expect(erro.codigo).to eq('leitura_expirou') }
    end
  end
end
