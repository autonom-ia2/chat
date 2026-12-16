import {
  canalDaMeta,
  estadoDaVolta,
  estadoDoPedido,
  perfilDoInstagram,
} from '../metaDaJornada';

// #3911 — o que a volta do login do Instagram quer dizer, e o @ do perfil.

describe('estadoDaVolta', () => {
  it('sem erro no endereço, não muda a tela', () => {
    expect(estadoDaVolta({})).toBe('');
  });

  it('limite de canais do plano', () => {
    expect(estadoDaVolta({ code: '402' })).toBe('limite');
    expect(
      estadoDaVolta({ errorType: 'CustomExceptions::Inbox::LimitExceeded' })
    ).toBe('limite');
  });

  it('a pessoa tocou em Cancelar', () => {
    expect(
      estadoDaVolta({ errorType: 'authorization_error', code: '400' })
    ).toBe('saiu');
  });

  it('o canal não liberado ou a criação pausada', () => {
    expect(estadoDaVolta({ errorType: 'forbidden', code: '422' })).toBe('fora');
  });

  it('o resto é "não confirmou"', () => {
    expect(estadoDaVolta({ errorType: 'OAuthException', code: '400' })).toBe(
      'nao-confirmou'
    );
    expect(estadoDaVolta({ errorType: 'InstagramApiError', code: '500' })).toBe(
      'nao-confirmou'
    );
  });
});

describe('estadoDoPedido', () => {
  it('forbidden é "fora"; o resto, "não abriu"', () => {
    expect(
      estadoDoPedido({ response: { data: { error_code: 'forbidden' } } })
    ).toBe('fora');
    expect(
      estadoDoPedido({ response: { data: { error_code: 'meta_unavailable' } } })
    ).toBe('nao-abriu');
    expect(estadoDoPedido(new Error('rede'))).toBe('nao-abriu');
  });
});

describe('perfilDoInstagram', () => {
  it('põe o @ no nome de usuário', () => {
    expect(perfilDoInstagram({ provider_name: 'lojaexemplo' })).toBe(
      '@lojaexemplo'
    );
    expect(perfilDoInstagram({ name: '@loja' })).toBe('@loja');
    expect(perfilDoInstagram(null)).toBe('');
  });
});

describe('canalDaMeta', () => {
  it('o Instagram pelo @, a Página pelo nome, e nada nos outros canais', () => {
    expect(
      canalDaMeta({ channel_type: 'Channel::Instagram', provider_name: 'loja' })
    ).toMatchObject({ chave: 'instagram', perfil: '@loja' });
    expect(
      canalDaMeta({ channel_type: 'Channel::FacebookPage', name: 'Loja' })
    ).toMatchObject({
      chave: 'facebook',
      perfil: 'Loja',
      textos: 'CONECTAR_META.FACEBOOK',
    });
    expect(canalDaMeta({ channel_type: 'Channel::Email' })).toBeNull();
    expect(canalDaMeta(undefined)).toBeNull();
  });
});
