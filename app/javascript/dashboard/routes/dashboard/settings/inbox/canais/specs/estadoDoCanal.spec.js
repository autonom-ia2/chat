import {
  ESTADOS,
  SELOS,
  comProblema,
  estadoDoCanal,
  nomeEEndereco,
  plataformaDoLogin,
  tipoDoCanal,
} from '../estadoDoCanal';
import { haQuantoTempo } from '../haQuantoTempo';
import { comNonoDigito } from 'dashboard/components-next/conversa-canal/mais/telefoneDoPais';
import { getInboxIdentifier } from 'dashboard/helper/inbox';

// #3614 — o estado de cada canal só com o que a lista de caixas traz.

const celular = extra => ({
  id: 1,
  name: 'Vendas',
  channel_type: 'Channel::Api',
  waha_provider: true,
  waha_phone_number: '+5511987654321',
  ...extra,
});

describe('estadoDoCanal', () => {
  it('lê cada estado da lista de caixas', () => {
    expect(estadoDoCanal(celular())).toBe(ESTADOS.FUNCIONANDO);
    expect(
      estadoDoCanal(
        celular({ waha_desconectada: true, waha_desconectada_desde: 10 })
      )
    ).toBe(ESTADOS.CAIU);
    expect(estadoDoCanal(celular({ waha_desconectada: true }))).toBe(
      ESTADOS.NUNCA_CONECTOU
    );
    // Criado agora, QR ainda não lido: a queda não foi confirmada, mas ele não está funcionando.
    expect(estadoDoCanal(celular({ waha_nunca_conectada: true }))).toBe(
      ESTADOS.NUNCA_CONECTOU
    );
    expect(
      estadoDoCanal(celular({ waha_desconectada: true, waha_motivo: 'banned' }))
    ).toBe(ESTADOS.BLOQUEADO);
    expect(
      estadoDoCanal(
        celular({ waha_desconectada: true, waha_motivo: 'engine_issue' })
      )
    ).toBe(ESTADOS.EM_CONSERTO);
    expect(
      estadoDoCanal({
        channel_type: 'Channel::Instagram',
        reauthorization_required: true,
      })
    ).toBe(ESTADOS.PEDE_LOGIN);
  });

  // #3793 PR 7: o e-mail diz por que parou; só o login vencido pede entrar de novo.
  it('mostra o e-mail parado pelo motivo, inclusive a caixa de senha', () => {
    const email = extra => ({ channel_type: 'Channel::Email', ...extra });
    expect(
      estadoDoCanal(email({ email_motivo_da_queda: 'login_recusado' }))
    ).toBe(ESTADOS.EMAIL_PARADO);
    // #3715: a leitura segue; só as respostas não saem.
    expect(
      estadoDoCanal(email({ email_motivo_da_queda: 'envio_recusado' }))
    ).toBe(ESTADOS.EMAIL_NAO_SAI);
    expect(
      estadoDoCanal(
        email({
          provider: 'microsoft',
          reauthorization_required: true,
          email_motivo_da_queda: 'chave_recusada',
        })
      )
    ).toBe(ESTADOS.EMAIL_PARADO);
    expect(
      estadoDoCanal(
        email({
          provider: 'google',
          reauthorization_required: true,
          email_motivo_da_queda: 'acesso_revogado',
        })
      )
    ).toBe(ESTADOS.PEDE_LOGIN);
  });

  it('põe primeiro o que a pessoa resolve e por último o que é nosso', () => {
    const lista = [
      { id: 1, waha_desconectada: true, waha_motivo: 'engine_issue' },
      { id: 2 },
      { id: 3, waha_desconectada: true, waha_motivo: 'banned' },
      { id: 4, reauthorization_required: true },
      { id: 5, waha_desconectada: true, waha_desconectada_desde: 9 },
    ];
    expect(comProblema(lista).map(({ caixa }) => caixa.id)).toEqual([
      5, 4, 3, 1,
    ]);
  });

  it('todo selo tem texto e ponto colorido, e em conserto é âmbar', () => {
    Object.values(ESTADOS).forEach(estado => {
      expect(SELOS[estado].chave).toBeTruthy();
      expect(SELOS[estado].ponto.startsWith('bg-n-')).toBe(true);
    });
    expect(SELOS[ESTADOS.FUNCIONANDO].chave).toBe('FUNCIONANDO');
    expect(SELOS[ESTADOS.CAIU].chave).toBe('DESCONECTADO');
    expect(SELOS[ESTADOS.EM_CONSERTO].chave).toBe('EM_CONSERTO');
    expect(SELOS[ESTADOS.EM_CONSERTO].tom).toContain('amber');
  });

  it('diz o tipo como a pessoa fala', () => {
    expect(tipoDoCanal(celular())).toBe('WHATSAPP_CELULAR');
    expect(tipoDoCanal({ channel_type: 'Channel::Whatsapp' })).toBe(
      'WHATSAPP_OFICIAL'
    );
    expect(tipoDoCanal({ channel_type: 'Channel::WebWidget' })).toBe('SITE');
    expect(tipoDoCanal({ channel_type: 'Channel::Api' })).toBe('API');
    expect(
      tipoDoCanal({ channel_type: 'Channel::TwilioSms', medium: 'whatsapp' })
    ).toBe('WHATSAPP');
  });

  it('o pedido de login aponta a plataforma certa', () => {
    expect(
      plataformaDoLogin({ channel_type: 'Channel::Email', provider: 'google' })
    ).toBe('GMAIL');
    expect(plataformaDoLogin({ channel_type: 'Channel::Instagram' })).toBe(
      'INSTAGRAM'
    );
    expect(plataformaDoLogin({ channel_type: 'Channel::Whatsapp' })).toBe(
      'FACEBOOK'
    );
  });
});

describe('nomeEEndereco', () => {
  it('Instagram com o nome do perfil aparece com @; nome trocado fica como está (#3911)', () => {
    const instagram = name => ({
      channel_type: 'Channel::Instagram',
      provider_name: 'lojaexemplo',
      name,
    });
    expect(nomeEEndereco(instagram('lojaexemplo')).nome).toBe('@lojaexemplo');
    expect(nomeEEndereco(instagram('@LojaExemplo')).nome).toBe('@lojaexemplo');
    expect(nomeEEndereco(instagram('Loja do Centro')).nome).toBe(
      'Loja do Centro'
    );
  });

  it('nome como foi escrito, com o endereço ao lado', () => {
    expect(nomeEEndereco(celular({ name: 'vendas SP' }))).toEqual({
      nome: 'vendas SP',
      endereco: '+55 11 98765-4321',
    });
  });

  it('nome que é só o número do canal aparece uma vez, formatado', () => {
    expect(
      nomeEEndereco(
        celular({ name: '5551996569128', waha_phone_number: '+555196569128' })
      )
    ).toEqual({ nome: '+55 51 99656-9128', endereco: '' });
  });

  it('o token do canal API não aparece', () => {
    expect(
      nomeEEndereco({
        name: 'Site antigo',
        channel_type: 'Channel::Api',
        inbox_identifier: 'abc123xyz',
      })
    ).toEqual({ nome: 'Site antigo', endereco: '' });
  });
});

describe('número do WhatsApp do celular sem o nono dígito', () => {
  it('a sessão guarda o celular antigo sem o 9; a tela mostra com', () => {
    expect(comNonoDigito('+555196569128')).toBe('+5551996569128');
    expect(
      getInboxIdentifier(celular({ waha_phone_number: '+555196569128' }))
    ).toBe('+55 51 99656-9128');
  });

  it('fixo, número já com o 9 e outro país ficam como estão', () => {
    expect(comNonoDigito('+555133334444')).toBe('+555133334444');
    expect(comNonoDigito('+5551996569128')).toBe('+5551996569128');
    expect(comNonoDigito('+14155552671')).toBe('+14155552671');
  });
});

describe('haQuantoTempo', () => {
  it('diz quanto tempo faz no idioma do painel', () => {
    const agora = 1_000_000;
    expect(haQuantoTempo(agora - 2 * 3600, { locale: 'pt_BR', agora })).toBe(
      'há 2 horas'
    );
    expect(haQuantoTempo(agora - 5 * 60, { locale: 'pt_BR', agora })).toBe(
      'há 5 minutos'
    );
    expect(haQuantoTempo(agora - 3 * 86400, { locale: 'pt_BR', agora })).toBe(
      'há 3 dias'
    );
    expect(haQuantoTempo(null, { locale: 'pt_BR', agora })).toBe('');
  });
});
