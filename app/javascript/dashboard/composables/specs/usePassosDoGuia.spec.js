import {
  telaDoEndereco,
  usePassosDoGuia,
} from 'dashboard/composables/usePassosDoGuia';

const conta = resto => `/app/accounts/1/${resto}`;

describe('usePassosDoGuia (#4084)', () => {
  it('detalhe, aba e formulário são da mesma tela do menu', () => {
    const tela = resto => telaDoEndereco(conta(resto));
    expect(tela('settings/inboxes/new/telegram')).toBe(
      tela('settings/inboxes/list')
    );
    expect(tela('conversations/12')).toBe(tela('dashboard'));
    expect(tela('settings/labels')).not.toBe(tela('settings/inboxes/list'));
  });

  it('os passos ficam nas telas da resposta e somem fora delas', () => {
    const { passos, guardar, mudouDeTela, chegou } = usePassosDoGuia();
    guardar({
      texto: 'Faça',
      enderecos: [conta('settings/labels'), conta('contacts')],
    });

    mudouDeTela(conta('settings/labels/list'));
    chegou(conta('settings/labels/list'));
    mudouDeTela(conta('contacts/9'));
    expect(passos.value.texto).toBe('Faça');

    mudouDeTela(conta('reports/overview'));
    expect(passos.value).toBeNull();
  });

  it('vale também a tela em que o endereço parou', () => {
    const { passos, guardar, mudouDeTela, chegou } = usePassosDoGuia();
    guardar({ texto: 'Faça', enderecos: [conta('crm')] });

    mudouDeTela(conta('kanban/3'));
    chegou(conta('kanban/3'));
    mudouDeTela(conta('kanban/4'));
    expect(passos.value).not.toBeNull();
  });

  it('quem já estava na tela também chegou: a próxima, alheia, tira os passos', () => {
    const { passos, guardar, mudouDeTela, chegou } = usePassosDoGuia();
    guardar({ texto: 'Faça', enderecos: [conta('contacts')] });

    chegou(conta('contacts'));
    mudouDeTela(conta('reports/overview'));
    expect(passos.value).toBeNull();
  });

  // #4083
  describe('o próximo a conferir é o que a pessoa ainda não abriu', () => {
    const CHEGOU = conta('crm/kanban');
    const naResposta = (aConferir, resto) => ({
      mensagem: 1,
      texto: 'Confira',
      enderecos: [],
      aConferir,
      ...resto,
    });

    it('o card só conta quando abre: desistiu da troca, o botão dele volta', () => {
      const { proximo, guardar, indoVer, chegou, abriuCard, naoAbriu } =
        usePassosDoGuia();
      const cards = ['7', '9'].map(card => ({ chave: `card ${card}`, card }));
      guardar(naResposta(cards, { vendo: 'card 7' }));
      expect(proximo.value.card).toBe('9');
      chegou(CHEGOU);
      abriuCard(7, true);

      indoVer('card 9');
      chegou(CHEGOU);
      expect(proximo.value).toBeUndefined();
      naoAbriu();
      expect(proximo.value.card).toBe('9');

      abriuCard(9, true);
      expect(proximo.value).toBeUndefined();
    });

    it('outras telas contam ao chegar; voltar à mesma resposta mantém, outra começa de novo', () => {
      const { proximo, guardar, indoVer, chegou } = usePassosDoGuia();
      const telas = ['rita', 'marcos', 'ana'].map(chave => ({ chave }));
      guardar(naResposta(telas, { vendo: 'marcos' }));
      chegou(CHEGOU);
      indoVer('rita');
      chegou(CHEGOU);
      expect(proximo.value.chave).toBe('ana');

      guardar(naResposta(telas, { vendo: 'ana' }));
      expect(proximo.value).toBeUndefined();

      guardar(naResposta(telas, { mensagem: 2, vendo: 'rita' }));
      expect(proximo.value.chave).toBe('marcos');
    });
  });
});
