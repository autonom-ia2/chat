import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import EntradaDeFora from '../../components/carteira/EntradaDeFora.vue';
import SeloDoSeguro from '../../components/carteira/SeloDoSeguro.vue';
import PalavrasSimples from '../../components/carteira/renovacao/PalavrasSimples.vue';
import { doCampoDeData } from '../../carteira/formatosDoSeguro';
import { DO_RODAPE, rodapeDoSeguro } from '../../carteira/rodapeDoSeguro';
import {
  PASSOS_DE_FORA,
  useSeguroDeFora,
} from '../../carteira/useSeguroDeFora';
import { aoMeioDia, daCarteira, recusa, textoDe } from './apoio';

// #2899 (E6.5 e E6.6) — o seguro de outra corretora (ler o PDF, conferir, dizer
// se quer o lembrete, que já guarda, e desfazer) e o seguro em palavras simples
// (escrever, alterar, mandar só no clique, copiar quando não dá para mandar),
// com o texto de verdade em pt_BR. A fonte é de mentira; nada vai ao servidor.
const { LIMITE_EM_MB } = vi.hoisted(() => ({ LIMITE_EM_MB: 40 }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: { maximumFileUploadSize: LIMITE_EM_MB } }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/components-next/TeleportWithDirection.vue', async () => ({
  default: (await import('./apoio')).TeleportFalso,
}));
vi.mock('dashboard/api/relacionamentosSeguros', () => ({ default: {} }));

withFullI18n('pt_BR');

const PESSOA = 23;
const ANEXO = 31;
const LIDA = {
  leituraId: 5,
  lido: {
    tipo: 'auto',
    seguradora: 'Seguradora Exemplo',
    termina: aoMeioDia(2027, 3, 10),
    corretora: null,
  },
  tambem: [
    { campo: 'numero', valor: 'EX-000222', confira: false },
    { campo: 'valor', valor: 1250, confira: true },
  ],
};

const fonteDeFora = (mudar = {}) => ({
  usaDemo: false,
  arquivosDeFora: vi.fn().mockResolvedValue([
    {
      id: ANEXO,
      nome: 'apolice-de-outra.pdf',
      quando: aoMeioDia(2026, 11, 2),
      doCliente: true,
    },
  ]),
  lerDeFora: vi.fn().mockResolvedValue(LIDA),
  guardarDeFora: vi
    .fn()
    .mockResolvedValue({ id: 70, deFora: true, lembreteAceitoEm: 1 }),
  apagarDeFora: vi.fn().mockResolvedValue(undefined),
  ...mudar,
});

describe('useSeguroDeFora', () => {
  const usar = fonte => useSeguroDeFora({ fonte, pessoaId: () => PESSOA });

  it('lê o PDF da conversa e enche o formulário; o que não foi achado fica vazio', async () => {
    const fonte = fonteDeFora();
    const seguro = usar(fonte);

    await seguro.abrir();
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.ARQUIVO);
    expect(seguro.arquivos.value).toHaveLength(1);

    await seguro.ler({ anexoId: ANEXO });

    expect(fonte.lerDeFora).toHaveBeenCalledWith(PESSOA, { anexoId: ANEXO });
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.LIDO);
    expect(seguro.formulario.value).toEqual({
      tipo: 'auto',
      seguradora: 'Seguradora Exemplo',
      termina: '2027-03-10',
      corretora: '',
    });
    expect(seguro.naoAchou.value).toEqual(['corretora']);
  });

  it('a resposta do lembrete guarda; o valor a conferir só vai quando a pessoa diz que está certo', async () => {
    const fonte = fonteDeFora();
    const seguro = usar(fonte);
    await seguro.ler({ anexoId: ANEXO });

    seguro.trocarConfirmado('valor');
    await seguro.guardar(true);

    expect(fonte.guardarDeFora).toHaveBeenCalledWith(PESSOA, {
      leituraId: 5,
      querLembrete: true,
      campos: {
        tipo: 'auto',
        seguradora: 'Seguradora Exemplo',
        termina: doCampoDeData('2027-03-10'),
        corretora: '',
      },
      confirmados: ['valor'],
    });
  });

  it('o PDF que não é apólice não oferece ler de novo; a falha da leitura oferece e diz o que fazer', async () => {
    const lerDeFora = vi
      .fn()
      .mockRejectedValueOnce(recusa('nao_e_apolice'))
      .mockRejectedValueOnce(recusa('nao_deu_para_ler'))
      .mockResolvedValueOnce(LIDA);
    const seguro = usar(fonteDeFora({ lerDeFora }));

    await seguro.ler({ anexoId: ANEXO });
    expect(seguro.erro.value).toBe(
      'RELACIONAMENTOS_CARTEIRA.RECUSAS.NAO_E_APOLICE'
    );
    expect(seguro.podeTentarDeNovo.value).toBe(false);

    await seguro.ler({ anexoId: ANEXO });
    expect(seguro.erro.value).toBe(
      'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_DEU_PARA_LER'
    );
    expect(seguro.podeTentarDeNovo.value).toBe(true);

    seguro.tentarDeNovo();
    await flushPromises();
    expect(lerDeFora).toHaveBeenCalledTimes(3);
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.LIDO);
  });

  it('o seguro repetido e o texto comprido demais têm frase própria', async () => {
    const guardarDeFora = vi
      .fn()
      .mockRejectedValueOnce(recusa('seguro_de_fora_repetido'))
      .mockRejectedValueOnce(recusa('texto_longo'));
    const seguro = usar(fonteDeFora({ guardarDeFora }));
    await seguro.ler({ anexoId: ANEXO });

    await seguro.guardar(false);
    expect(seguro.erro.value).toBe('RELACIONAMENTOS_CARTEIRA.DE_FORA.REPETIDO');

    await seguro.guardar(false);
    expect(seguro.erro.value).toBe(
      'RELACIONAMENTOS_CARTEIRA.DE_FORA.TEXTO_LONGO'
    );
    expect(seguro.corrigindo.value).toBe(true);
    expect(guardarDeFora).toHaveBeenCalledTimes(2);
  });

  describe('guardar que cai no meio (#4126)', () => {
    beforeEach(() => vi.useFakeTimers());
    afterEach(() => vi.useRealTimers());

    const caindo = async guardarDeFora => {
      const fonte = fonteDeFora({ guardarDeFora });
      const seguro = usar(fonte);
      await seguro.ler({ anexoId: ANEXO });
      seguro.mudar('corretora', 'Corretora Escrita');
      const pedido = seguro.guardar(true);
      await vi.runAllTimersAsync();
      return { fonte, seguro, guardado: await pedido };
    };

    it('tenta de novo sozinho, com o mesmo pedido', async () => {
      const guardarDeFora = vi
        .fn()
        .mockRejectedValueOnce(new Error('rede'))
        .mockResolvedValueOnce({ id: 70 });
      const { seguro, guardado } = await caindo(guardarDeFora);

      expect(guardado).toEqual({ id: 70 });
      expect(seguro.erro.value).toBe('');
      expect(guardarDeFora.mock.calls[1]).toEqual(guardarDeFora.mock.calls[0]);
    });

    it('se não der, a frase aparece, o que foi conferido fica e o PDF não é lido de novo', async () => {
      const { fonte, seguro, guardado } = await caindo(
        vi.fn().mockRejectedValue(new Error('rede'))
      );

      expect(guardado).toBeNull();
      expect(seguro.erro.value).toBe(
        'RELACIONAMENTOS_CARTEIRA.DE_FORA.NAO_GUARDOU'
      );
      expect(seguro.passo.value).toBe(PASSOS_DE_FORA.LIDO);
      expect(seguro.formulario.value.corretora).toBe('Corretora Escrita');
      expect(seguro.guardando.value).toBeNull();
      expect(fonte.lerDeFora).toHaveBeenCalledTimes(1);
    });

    it('a leitura que não existe mais volta à escolha, com Tentar de novo', async () => {
      const { fonte, seguro } = await caindo(
        vi.fn().mockRejectedValue(recusa('leitura_expirou'))
      );

      expect(fonte.guardarDeFora).toHaveBeenCalledTimes(1);
      expect(seguro.passo.value).toBe(PASSOS_DE_FORA.ARQUIVO);
      expect(seguro.podeTentarDeNovo.value).toBe(true);
    });
  });

  it('reabrir continua a leitura da mesma pessoa; a de outra e a já guardada começam de novo', async () => {
    let pessoa = PESSOA;
    const fonte = fonteDeFora();
    const seguro = useSeguroDeFora({ fonte, pessoaId: () => pessoa });
    await seguro.abrir();
    await seguro.ler({ anexoId: ANEXO });
    seguro.mudar('seguradora', 'Seguradora Escrita');

    await seguro.abrir();
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.LIDO);
    expect(seguro.formulario.value.seguradora).toBe('Seguradora Escrita');

    pessoa = 24;
    await seguro.abrir();
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.ARQUIVO);

    await seguro.ler({ anexoId: ANEXO });
    await seguro.guardar(true);
    await seguro.abrir();
    expect(seguro.passo.value).toBe(PASSOS_DE_FORA.ARQUIVO);
    expect(fonte.lerDeFora).toHaveBeenCalledTimes(2);
  });
});

describe('EntradaDeFora', () => {
  const montadas = [];
  const montar = fonte => {
    const peca = mount(EntradaDeFora, {
      props: { pessoaId: PESSOA, fonte, nome: 'Marina Exemplo de Souza' },
      attachTo: document.body,
    });
    montadas.push(peca);
    return peca;
  };

  afterEach(() => {
    montadas.splice(0).forEach(peca => peca.unmount());
    document.body.innerHTML = '';
  });

  it('do PDF da conversa ao seguro guardado com o lembrete, e o Desfazer apaga', async () => {
    const fonte = fonteDeFora();
    const peca = montar(fonte);

    await peca.find(daCarteira('entrada-de-fora')).trigger('click');
    await flushPromises();
    expect(peca.text()).toContain('Qual é o PDF do seguro?');
    expect(document.activeElement.textContent).toContain(
      'Qual é o PDF do seguro?'
    );

    await peca.find(daCarteira('de-fora-arquivo')).trigger('click');
    await flushPromises();
    expect(peca.text()).toContain('O que eu li no PDF');
    expect(peca.text()).toContain('Marina quer o lembrete da renovação?');
    const confira = peca.find(daCarteira('esta-certo'));
    expect(confira.attributes('role')).toBe('switch');
    expect(confira.attributes('aria-checked')).toBe('false');
    expect(confira.attributes('aria-labelledby')).toBeTruthy();

    await peca.find(daCarteira('guardar-com-lembrete')).trigger('click');
    await flushPromises();

    expect(fonte.guardarDeFora).toHaveBeenCalledWith(
      PESSOA,
      expect.objectContaining({ querLembrete: true, confirmados: [] })
    );
    expect(peca.text()).toContain(
      'Seguro de outra corretora guardado na ficha, com o lembrete da renovação.'
    );
    expect(peca.emitted('mudou')).toHaveLength(1);

    await peca.find(daCarteira('desfazer')).trigger('click');
    await flushPromises();

    expect(fonte.apagarDeFora).toHaveBeenCalledWith(70);
    expect(peca.text()).toContain('Desfeito. O seguro saiu da ficha.');
  });

  describe('conferir o que foi lido (#4126)', () => {
    const CHEIA = {
      ...LIDA,
      lido: { ...LIDA.lido, corretora: 'Corretora Exemplo' },
    };
    const lendo = async lida => {
      const fonte = fonteDeFora({ lerDeFora: vi.fn().mockResolvedValue(lida) });
      const peca = montar(fonte);
      await peca.find(daCarteira('entrada-de-fora')).trigger('click');
      await flushPromises();
      await peca.find(daCarteira('de-fora-arquivo')).trigger('click');
      await flushPromises();
      return { fonte, peca };
    };
    const resumo = peca => textoDe(peca, daCarteira('de-fora-resumo'));

    it('leu tudo: só o resumo, sem campo aberto, com tudo o que vai ser guardado', async () => {
      const { peca } = await lendo(CHEIA);

      expect(peca.findAll('input:not([type="file"])')).toHaveLength(0);
      expect(peca.find('[role="combobox"]').exists()).toBe(false);
      [
        'Seguradora Exemplo',
        'Auto',
        '10/03/2027',
        'Corretora Exemplo',
        'EX-000222',
        '1.250,00',
      ].forEach(texto => expect(resumo(peca)).toContain(texto));
    });

    it('só o que ficou em branco abre como campo, e continua aberto depois de escrito', async () => {
      const { fonte, peca } = await lendo(LIDA);
      const campos = () => peca.findAll('input:not([type="file"])');

      expect(peca.text()).toContain('Corretora em que o seguro está hoje');
      expect(campos()).toHaveLength(1);
      await campos()[0].setValue('Corretora Escrita');
      expect(campos()).toHaveLength(1);

      await peca.find(daCarteira('guardar-sem-lembrete')).trigger('click');
      await flushPromises();
      expect(fonte.guardarDeFora.mock.calls[0][1]).toMatchObject({
        querLembrete: false,
        campos: { corretora: 'Corretora Escrita' },
      });
    });

    it('"Corrigir" abre os quatro campos com o que foi lido e leva o foco ao primeiro', async () => {
      const { peca } = await lendo(CHEIA);
      await peca.find(daCarteira('de-fora-corrigir')).trigger('click');
      await flushPromises();

      const valores = peca
        .findAll('input:not([type="file"])')
        .map(campo => campo.element.value);
      expect(valores).toEqual([
        'Seguradora Exemplo',
        '2027-03-10',
        'Corretora Exemplo',
      ]);
      expect(document.activeElement.getAttribute('role')).toBe('combobox');
      expect(peca.find(daCarteira('de-fora-corrigir')).exists()).toBe(false);
    });

    it('sem a data não guarda: diz o que falta e leva o foco ao campo', async () => {
      const { fonte, peca } = await lendo({
        ...CHEIA,
        lido: { ...CHEIA.lido, termina: null },
      });
      await peca.find(daCarteira('guardar-com-lembrete')).trigger('click');
      await flushPromises();

      expect(fonte.guardarDeFora).not.toHaveBeenCalled();
      expect(textoDe(peca, daCarteira('falta'))).toBe(
        'Escolha a data em que o seguro termina.'
      );
      expect(document.activeElement.type).toBe('date');
    });

    it('a conversa que muda com a gaveta aberta não mostra o seguro de quem estava nela', async () => {
      const { peca } = await lendo(CHEIA);
      await peca.setProps({ pessoaId: 24 });
      await flushPromises();

      expect(peca.find(daCarteira('de-fora-lido')).exists()).toBe(false);
      expect(peca.text()).toContain('Qual é o PDF do seguro?');
    });
  });

  it('a lista de PDFs que falha oferece Tentar de novo', async () => {
    const arquivosDeFora = vi
      .fn()
      .mockRejectedValueOnce(new Error('rede'))
      .mockResolvedValueOnce([]);
    const peca = montar(fonteDeFora({ arquivosDeFora }));

    await peca.find(daCarteira('entrada-de-fora')).trigger('click');
    await flushPromises();
    const tentar = peca
      .findAll('button')
      .find(botao => botao.text() === 'Tentar de novo');
    await tentar.trigger('click');
    await flushPromises();

    expect(arquivosDeFora).toHaveBeenCalledTimes(2);
    expect(peca.find(daCarteira('soltar-pdf')).exists()).toBe(true);
    expect(peca.find(daCarteira('escolher-pdf')).exists()).toBe(false);
  });

  describe('muitos PDFs na conversa', () => {
    const umPdf = (doCliente, posicao) => ({
      id: posicao,
      nome: `arquivo-${posicao}.pdf`,
      quando: aoMeioDia(2026, 11, posicao),
      doCliente,
    });
    const abrirCom = async (quantos, mudar = {}) => {
      const lista = Array.from({ length: quantos }, (_, i) =>
        umPdf(i < 2, i + 1)
      );
      const fonte = fonteDeFora({
        arquivosDeFora: vi.fn().mockResolvedValue(lista),
        ...mudar,
      });
      const peca = montar(fonte);
      await peca.find(daCarteira('entrada-de-fora')).trigger('click');
      await flushPromises();
      return { fonte, peca };
    };
    const linhas = peca => peca.findAll(daCarteira('de-fora-arquivo'));
    const escolhido = async (peca, arquivo) => {
      const seletor = peca.find('input[type="file"]');
      Object.defineProperty(seletor.element, 'files', {
        value: [arquivo],
        configurable: true,
      });
      await seletor.trigger('change');
      await flushPromises();
    };

    it('mostra três, diz quem mandou cada um, e "Ver mais" abre o resto com o foco no quarto', async () => {
      const { peca } = await abrirCom(16);

      expect(linhas(peca)).toHaveLength(3);
      expect(linhas(peca)[0].text()).toContain('O cliente mandou em');
      expect(linhas(peca)[2].text()).toContain('Sua corretora mandou em');
      expect(peca.find(daCarteira('escolher-pdf')).exists()).toBe(true);

      const mais = peca.find(daCarteira('de-fora-ver-mais'));
      expect(mais.text()).toBe('Ver mais 13 PDFs');
      await mais.trigger('click');
      await flushPromises();

      expect(linhas(peca)).toHaveLength(16);
      expect(document.activeElement).toBe(linhas(peca)[3].element);
      expect(peca.find(daCarteira('de-fora-ver-mais')).exists()).toBe(false);
    });

    it('com quatro mostra os quatro; com a lista cheia não diz quantos faltam', async () => {
      const { peca } = await abrirCom(4);
      expect(linhas(peca)).toHaveLength(4);
      expect(peca.find(daCarteira('de-fora-ver-mais')).exists()).toBe(false);

      const { peca: cheia } = await abrirCom(20);
      expect(cheia.find(daCarteira('de-fora-ver-mais')).text()).toBe(
        'Ver mais PDFs'
      );
    });

    it('o PDF grande demais leva o foco ao erro, e "Tentar de novo" não relê o anterior', async () => {
      const lerDeFora = vi
        .fn()
        .mockRejectedValueOnce(recusa('nao_deu_para_ler'));
      const { peca } = await abrirCom(16, { lerDeFora });
      await linhas(peca)[0].trigger('click');
      await flushPromises();
      expect(peca.find(daCarteira('de-fora-tentar')).exists()).toBe(true);

      const grande = new File(['%PDF'], 'grande.pdf');
      Object.defineProperty(grande, 'size', {
        value: (LIMITE_EM_MB + 1) * 1024 * 1024,
      });
      await escolhido(peca, grande);

      expect(lerDeFora).toHaveBeenCalledTimes(1);
      expect(document.activeElement).toBe(
        peca.find(daCarteira('de-fora-erro')).element
      );
      expect(peca.find(daCarteira('de-fora-tentar')).exists()).toBe(false);
    });

    it('a lista não abriu: dá para escolher do aparelho assim mesmo', async () => {
      const { fonte, peca } = await abrirCom(0, {
        arquivosDeFora: vi.fn().mockRejectedValue(new Error('rede')),
      });
      expect(peca.text()).toContain(
        'Não consegui mostrar os PDFs da conversa.'
      );

      const arquivo = new File(['%PDF'], 'apolice.pdf');
      await escolhido(peca, arquivo);

      expect(fonte.lerDeFora).toHaveBeenCalledWith(PESSOA, { arquivo });
      expect(peca.text()).toContain('O que eu li no PDF');
    });

    it('a lista não abriu e o PDF escolhido é grande demais: diz a quem pedir, e a lista volta sozinha', async () => {
      const lista = [umPdf(true, 1), umPdf(true, 2)];
      const { peca } = await abrirCom(0, {
        arquivosDeFora: vi
          .fn()
          .mockRejectedValueOnce(new Error('rede'))
          .mockResolvedValueOnce(lista),
      });
      const grande = new File(['%PDF'], 'grande.pdf');
      Object.defineProperty(grande, 'size', {
        value: (LIMITE_EM_MB + 1) * 1024 * 1024,
      });
      await escolhido(peca, grande);

      expect(peca.text()).toContain('Peça ao cliente o PDF da apólice');
      expect(linhas(peca)).toHaveLength(2);
    });

    it('o PDF da conversa que o servidor recusa por tamanho não oferece ler de novo', async () => {
      const { peca } = await abrirCom(3, {
        lerDeFora: vi.fn().mockRejectedValue(recusa('arquivo_grande')),
      });
      await linhas(peca)[0].trigger('click');
      await flushPromises();

      expect(peca.text()).toContain('Peça ao cliente o PDF da apólice');
      expect(peca.find(daCarteira('de-fora-tentar')).exists()).toBe(false);
    });

    it('o PDF solto em qualquer ponto é lido uma vez só, e fora da escolha não', async () => {
      const { fonte, peca } = await abrirCom(5);
      const arquivo = new File(['%PDF'], 'apolice.pdf');
      const soltar = async tipo => {
        const evento = new Event(tipo, { bubbles: true, cancelable: true });
        evento.dataTransfer = { types: ['Files'], files: [arquivo] };
        document.body.dispatchEvent(evento);
        await flushPromises();
      };

      await soltar('dragover');
      expect(peca.find(daCarteira('de-fora-arrastando')).exists()).toBe(true);
      await soltar('drop');
      expect(peca.text()).toContain('O que eu li no PDF');
      await soltar('drop');

      expect(fonte.lerDeFora).toHaveBeenCalledTimes(1);
    });
  });
});

describe('PalavrasSimples', () => {
  const TEXTO = 'Oi, Marina!\nÉ o seguro do seu carro.';
  const VALE = 'Vale o que está escrito na sua apólice.';
  const palavrasDe = (texto, envio = 'conversa', enviadoEm = null) => ({
    texto,
    enviadoEm,
    vale: VALE,
    envio,
  });
  const fontePalavras = (mudar = {}) => ({
    palavras: vi.fn().mockResolvedValue(palavrasDe(null)),
    escreverPalavras: vi.fn().mockResolvedValue(palavrasDe(TEXTO)),
    salvarPalavras: vi
      .fn()
      .mockImplementation((_id, texto) => Promise.resolve(palavrasDe(texto))),
    enviarPalavras: vi
      .fn()
      .mockResolvedValue(
        palavrasDe(TEXTO, 'conversa', aoMeioDia(2026, 11, 15))
      ),
    ...mudar,
  });
  const montar = fonte =>
    mount(PalavrasSimples, {
      props: { seguroId: 7, fonte, nome: 'Marina' },
      attachTo: document.body,
    });

  afterEach(() => {
    document.body.innerHTML = '';
    vi.clearAllMocks();
  });

  it('escreve só no clique, mostra o texto com a frase do fim e manda só no clique de Enviar', async () => {
    const fonte = fontePalavras();
    const peca = montar(fonte);
    await flushPromises();

    expect(fonte.escreverPalavras).not.toHaveBeenCalled();
    expect(fonte.enviarPalavras).not.toHaveBeenCalled();
    expect(textoDe(peca, daCarteira('escrever-palavras'))).toBe(
      'Escrever para Marina'
    );

    await peca.find(daCarteira('escrever-palavras')).trigger('click');
    await flushPromises();
    expect(textoDe(peca, daCarteira('previa-das-palavras'))).toBe(
      `${TEXTO}\n\n${VALE}`
    );
    expect(fonte.enviarPalavras).not.toHaveBeenCalled();

    await peca.find(daCarteira('enviar-palavras')).trigger('click');
    await flushPromises();
    expect(fonte.enviarPalavras).toHaveBeenCalledWith(7);
    expect(peca.emitted('mudou')).toHaveLength(1);
    expect(peca.find(daCarteira('palavras-enviadas')).exists()).toBe(true);
  });

  it('alterar guarda o texto da pessoa; vazio não sai da tela', async () => {
    const fonte = fontePalavras({
      palavras: vi.fn().mockResolvedValue(palavrasDe(TEXTO)),
    });
    const peca = montar(fonte);
    await flushPromises();

    await peca.find(daCarteira('alterar-palavras')).trigger('click');
    await peca.find('textarea').setValue('   ');
    await peca.find(daCarteira('salvar-palavras')).trigger('click');
    await flushPromises();
    expect(peca.text()).toContain('Escreva o texto antes de salvar.');
    expect(fonte.salvarPalavras).not.toHaveBeenCalled();

    await peca.find('textarea').setValue('Oi, Marina!\nTexto ajustado.');
    await peca.find(daCarteira('salvar-palavras')).trigger('click');
    await flushPromises();
    expect(fonte.salvarPalavras).toHaveBeenCalledWith(
      7,
      'Oi, Marina!\nTexto ajustado.'
    );
    expect(textoDe(peca, daCarteira('previa-das-palavras'))).toContain(
      'Texto ajustado.'
    );
  });

  it('sem conversa não há botão de enviar desligado: diz por quê e oferece copiar', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.assign(navigator, { clipboard: { writeText } });
    const fonte = fontePalavras({
      palavras: vi.fn().mockResolvedValue(palavrasDe(TEXTO, 'sem_conversa')),
    });
    const peca = montar(fonte);
    await flushPromises();

    expect(peca.find(daCarteira('enviar-palavras')).exists()).toBe(false);
    expect(textoDe(peca, daCarteira('palavras-sem-envio'))).toContain(
      'Marina não tem conversa aqui.'
    );

    await peca.find(daCarteira('copiar-palavras')).trigger('click');
    await flushPromises();
    expect(writeText).toHaveBeenCalledWith(`${TEXTO}\n\n${VALE}`);
    expect(useAlert).toHaveBeenCalledWith('Texto copiado.');
  });

  it('a conversa que fechou entre abrir e enviar passa a oferecer copiar', async () => {
    const fonte = fontePalavras({
      palavras: vi.fn().mockResolvedValue(palavrasDe(TEXTO)),
      enviarPalavras: vi.fn().mockRejectedValue(recusa('fora_da_janela')),
    });
    const peca = montar(fonte);
    await flushPromises();

    await peca.find(daCarteira('enviar-palavras')).trigger('click');
    await flushPromises();

    expect(peca.find(daCarteira('enviar-palavras')).exists()).toBe(false);
    expect(peca.find(daCarteira('copiar-palavras')).exists()).toBe(true);
    expect(textoDe(peca, daCarteira('erro-das-palavras'))).toContain(
      'Copie o texto e mande por outro caminho.'
    );
    expect(peca.emitted('mudou')).toBeUndefined();
  });

  it('escrever que falha vira Tentar de novo', async () => {
    const fonte = fontePalavras({
      escreverPalavras: vi
        .fn()
        .mockRejectedValue(recusa('nao_deu_para_escrever')),
    });
    const peca = montar(fonte);
    await flushPromises();

    await peca.find(daCarteira('escrever-palavras')).trigger('click');
    await flushPromises();

    expect(textoDe(peca, daCarteira('erro-das-palavras'))).toBe(
      'Não consegui escrever o texto agora. Tente de novo.'
    );
    expect(textoDe(peca, daCarteira('escrever-palavras'))).toBe(
      'Tentar de novo'
    );
  });
});

describe('o seguro de outra corretora no selo e no rodapé', () => {
  const SEGURO = {
    id: 9,
    tipo: 'auto',
    seguradora: 'Seguradora Exemplo',
    termina: aoMeioDia(2027, 3, 10),
    selo: 'ativo',
    dias: 115,
    temPdf: true,
    canceladoEm: null,
  };

  it('ganha o selo "De outra corretora" ao lado do selo de sempre', () => {
    const comSelo = mount(SeloDoSeguro, {
      props: { seguro: { ...SEGURO, deFora: true } },
    });
    const semSelo = mount(SeloDoSeguro, {
      props: { seguro: { ...SEGURO, deFora: false } },
    });

    expect(textoDe(comSelo, daCarteira('selo-de-fora'))).toBe(
      'De outra corretora'
    );
    expect(semSelo.find(daCarteira('selo-de-fora')).exists()).toBe(false);
  });

  it('no fim do "⋯" o seguro de fora se apaga; o da carteira se cancela', () => {
    const agora = aoMeioDia(2026, 11, 15) * 1000;
    const deFora = rodapeDoSeguro({ ...SEGURO, deFora: true }, { agora });
    const daCorretora = rodapeDoSeguro({ ...SEGURO, deFora: false }, { agora });

    expect(deFora.menu.at(-1)).toBe(DO_RODAPE.APAGAR_DE_FORA);
    expect(deFora.menu).not.toContain(DO_RODAPE.MARCAR_CANCELADO);
    expect(daCorretora.menu.at(-1)).toBe(DO_RODAPE.MARCAR_CANCELADO);
  });
});
