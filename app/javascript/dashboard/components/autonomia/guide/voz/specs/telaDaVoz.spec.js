import { fraseDeAgora, rostoDaBarra } from '../rostoDaBarra';
import { botoesDoConserto, textoParaCliente } from '../mensagemDoCartao';

describe('rostoDaBarra', () => {
  it.each([
    [{ situacao: 'permitir' }, 'FALTA_UM_TOQUE'],
    [{ situacao: 'ligada', fase: 'falando' }, 'FALANDO'],
    [{ situacao: 'ligada', fase: 'ouvindo' }, 'OUVINDO'],
    [{ situacao: 'segredo' }, 'NAO_OUVINDO'],
    [{ situacao: 'pausa' }, 'EM_PAUSA'],
    [{ situacao: 'caiu' }, 'CAIU'],
    [{ situacao: 'caiu', semRede: true }, 'SEM_INTERNET'],
  ])('%o mostra %s', (estado, esperado) => {
    expect(rostoDaBarra(estado).estado).toBe(esperado);
  });

  it('diz o que digitar, e muda quando a chave não funcionou', () => {
    const frase = segredo =>
      rostoDaBarra({ situacao: 'segredo', segredo }).frase;
    expect(['chave', 'senha', 'errada'].map(frase)).toEqual([
      'DIGITE_A_CHAVE',
      'DIGITE_NA_TELA',
      'PRECISA_DE_AJUDA',
    ]);
  });

  it('sem voz, há sempre onde escrever', () => {
    expect(rostoDaBarra({ situacao: 'caiu' }).campo).toBe(true);
  });
});

describe('botoesDoConserto', () => {
  it('a voz diz os botões que estão na tela', () => {
    const conserto = { rotulo: 'Escolher o número' };
    const opcoes = [{ rotulo: 'Loja Centro' }, { rotulo: 'Loja Norte' }];

    expect(botoesDoConserto(conserto)).toBe('Escolher o número');
    expect(botoesDoConserto({ ...conserto, opcoes })).toBe(
      'Loja Centro", "Loja Norte'
    );
  });
});

describe('fraseDeAgora', () => {
  it('mostra a última frase, e junta a curta demais com a de antes', () => {
    expect(fraseDeAgora('Criei o funil. Agora vou criar as etapas.')).toBe(
      'Agora vou criar as etapas.'
    );
    expect(fraseDeAgora('Quer que eu mande? Sim.')).toBe(
      'Quer que eu mande? Sim.'
    );
  });
});

describe('textoParaCliente', () => {
  const acao = (corpo, nome) => ({
    nome: nome || 'POST conversations/:conversation_id/messages',
    dados: { caminho: { conversation_id: '9' }, corpo },
  });

  it('só texto para o cliente vira a mensagem do cartão', () => {
    expect(textoParaCliente(acao({ content: 'Oi, Rita!' }))).toEqual({
      conversaId: '9',
      texto: 'Oi, Rita!',
    });
  });

  it.each([
    [acao({ content: 'Oi', private: true })],
    [acao({ content: 'Oi', template_params: { name: 'x' } })],
    [acao({ content: 'Oi' }, 'POST campaigns')],
  ])('o resto mostra a descrição inteira', recebida => {
    expect(textoParaCliente(recebida)).toBeNull();
  });
});
