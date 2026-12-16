// #3910 — a mensagem que leva o código do chat a quem cuida do site, a mesma do "No seu site" do canal (decisão 2: o que
// muda nela muda nos dois). Usada na parte 2 da jornada e no Pronto, que manda de novo sem voltar.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useMapGetter } from 'dashboard/composables/store';
import { linkDoWhatsapp } from '../../../canal/noSeuSite/codigoDoSite';
import { siteDoEndereco } from './enderecoDoSite';

// A marca do fim da página vai como valor: escrita no texto traduzido, o i18n a trata como HTML.
export const FIM_DA_PAGINA = '</body>';

// `outroChat` (#3930): a conferência achou no site o código de outro canal, e a mensagem pede para tirar o de lá inteiro.
export const useMensagemDoSite = (caixa, { outroChat = ref(false) } = {}) => {
  const { t } = useI18n();
  const route = useRoute();
  const getAccount = useMapGetter('accounts/getAccount');

  // O site, sem https e sem www ("lojaexemplo.com.br"), e o link que abre.
  const site = computed(() => siteDoEndereco(caixa.value?.website_url));
  const linkDoSite = computed(() => {
    const guardado = caixa.value?.website_url || '';
    return guardado.includes('://') ? guardado : `https://${guardado}`;
  });
  const empresa = computed(
    () =>
      getAccount.value(Number(route.params.accountId))?.name ||
      caixa.value?.name ||
      ''
  );
  const codigo = computed(() => (caixa.value?.web_widget_script || '').trim());
  const qualMensagem = computed(() => {
    if (outroChat.value) return 'MENSAGEM_OUTRO_CHAT';
    return caixa.value?.site_bubble_in_code ? 'MENSAGEM_TROCAR' : 'MENSAGEM';
  });
  const mensagemCom = trecho =>
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    t(`CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.${qualMensagem.value}`, {
      empresa: empresa.value,
      site: site.value,
      codigo: trecho,
      fimDaPagina: FIM_DA_PAGINA,
    });
  const mensagem = computed(() => mensagemCom(codigo.value));
  const mensagemParaLer = computed(() =>
    mensagemCom(t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.CODIGO_VAI_AQUI'))
  );
  const assunto = computed(() =>
    t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ASSUNTO', {
      empresa: empresa.value,
    })
  );

  // O WhatsApp de quem manda abre com a mensagem escrita; a pessoa escolhe o contato lá e só toca em Enviar.
  const abrirNoWhatsapp = texto =>
    window.open(linkDoWhatsapp(texto), '_blank', 'noopener,noreferrer');

  return {
    site,
    linkDoSite,
    codigo,
    mensagem,
    mensagemParaLer,
    assunto,
    abrirNoWhatsapp,
  };
};
