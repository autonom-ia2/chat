import { fraseDeAgora, rostoDaBarra } from '../rostoDaBarra';
import {
  botoesDoConserto,
  consertoRespondido,
  textoParaCliente,
} from '../mensagemDoCartao';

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

// A mesma regra do servidor (`TrocaNaFila#outra_campanha?`).
describe('consertoRespondido, com a hora marcada que passou', () => {
  const etiquetas = (...ids) => ({
    audience: ids.map(id => ({ type: 'Label', id })),
  });
  const natal = (corpo, conserto) => ({
    nome: 'POST campaigns',
    dados: { caminho: {}, corpo: { title: 'Natal', ...corpo } },
    descricao: { conserto },
  });
  const respondeu = (antiga, nova, escreveu = 'Manda o Natal também') => {
    const conserto = { pedido: 'Quero outra hora.', agora: true };
    const item = { id: 1, acao: natal(antiga, conserto) };
    return consertoRespondido(
      [
        { ...item, message: { content: 'Confira.' } },
        { id: 2, message_type: 'user', message: { content: escreveu } },
        { id: 3, acao: natal(nova), message: { content: 'Confira.' } },
      ],
      item
    );
  };

  it('a mesma campanha para outras pessoas não responde: os dois cartões perguntam', () => {
    expect(respondeu(etiquetas(1), etiquetas(2))).toBe(false);
    expect(
      respondeu({ campaign_import_id: 1 }, { campaign_import_id: 2 })
    ).toBe(false);
  });

  it.each([
    ['as mesmas pessoas', etiquetas(1), etiquetas('1')],
    ['uma etiqueta em comum', etiquetas(1), etiquetas(1, 2)],
    ['público que não se conhece', etiquetas(1), {}],
    [
      'todos os contatos',
      etiquetas(1),
      { audience: [{ type: 'AllContacts' }] },
    ],
    ['etiqueta sem número', etiquetas(1), etiquetas(null)],
    ['lista e etiqueta', { campaign_import_id: 1 }, etiquetas(2)],
    [
      'o público em texto',
      etiquetas(1),
      { audience: JSON.stringify(etiquetas(1).audience) },
    ],
  ])('%s: é a correção', (_, antiga, nova) => {
    expect(respondeu(antiga, nova)).toBe(true);
  });

  it('a campanha que já existe é uma só, com qualquer público', () => {
    const muda = (corpo, conserto) => ({
      ...natal(corpo, conserto),
      nome: 'PATCH campaigns/:id',
      dados: { caminho: { id: 7 }, corpo },
    });
    const item = { id: 1, acao: muda(etiquetas(1), { agora: true }) };
    const nova = { id: 2, acao: muda(etiquetas(2)), message: { content: '' } };
    expect(consertoRespondido([nova], item)).toBe(true);
  });

  it('tocou em outra hora e respondeu com outro público: é a correção', () => {
    expect(respondeu(etiquetas(1), etiquetas(2), 'Quero outra hora.')).toBe(
      true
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
