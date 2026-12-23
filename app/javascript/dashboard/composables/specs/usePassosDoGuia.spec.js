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
});
