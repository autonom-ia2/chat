<script setup>
// #3910 — Conectar, parte 2 do chat do site (o "QR Code" do site): o código chegar ao site. Uma ação principal, mandar o
// código para quem cuida do site pelo WhatsApp da própria pessoa; e-mail, copiar e os três passos de quem cuida sozinho
// ficam ao lado. Nada gira antes de mandar, mas a tela consulta o sinal (#3687) o tempo todo: quando o chat carrega no
// mesmo site, ela fica verde e leva a Quem atende. Apareceu em outro endereço: pergunta se é esse o site. Não apareceu
// depois de a pessoa abrir o site: o servidor abre a página e a tela diz o que ele viu, com um passo (#3930); sem resposta
// dele, diz o que conferir, sem acusar ninguém. Sempre deixa seguir.
import { computed, nextTick, onBeforeUnmount, ref, toRef, watch } from 'vue';
import { I18nT, useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { email as emailValido } from '@vuelidate/validators';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Input from 'dashboard/components-next/input/Input.vue';
import { linkDoEmail } from '../../../canal/noSeuSite/codigoDoSite';
import { abrirEmail } from '../../adicionar/abrirEmail';
import MolduraDaJornada from '../MolduraDaJornada.vue';
import AvisoDaJornada from '../AvisoDaJornada.vue';
import BotaoDaJornada from '../BotaoDaJornada.vue';
import { ROTAS, rotaDoPasso } from '../jornada';
import DiagnosticoDoSite from './DiagnosticoDoSite.vue';
import EstaVendoOChat from './EstaVendoOChat.vue';
import { lerEndereco, ondeFoiVisto, vistoNoMesmoSite } from './enderecoDoSite';
import { FIM_DA_PAGINA, useMensagemDoSite } from './useMensagemDoSite';
import { useConferenciaDoSite } from './useConferenciaDoSite';
import { useSinalDoSite } from './useSinalDoSite';

const props = defineProps({
  inbox: { type: Object, required: true },
});

const { t } = useI18n();
const route = useRoute();
const store = useStore();
const eu = useMapGetter('getCurrentUser');
// O último resultado da conferência do servidor (#3930). Fica enquanto ela espera de novo: o que já se sabe do site não some.
const ultimoVisto = ref('');
// O código de outro canal está no site: a mensagem passa a pedir a troca.
const codigoDeOutroCanal = computed(
  () => ultimoVisto.value === 'codigo_de_outro_canal'
);
const {
  site,
  linkDoSite,
  codigo,
  mensagem,
  mensagemParaLer,
  assunto,
  abrirNoWhatsapp,
} = useMensagemDoSite(toRef(props, 'inbox'), { outroChat: codigoDeOutroCanal });

const CODIGO = 'CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.CODIGO';
const tk = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`${CODIGO}.${chave}`, valores);
const tm = (chave, valores) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.${chave}`, valores);

const TRECHO = 'px-1.5 py-0.5 font-mono text-sm rounded-md bg-n-alpha-2';
// O link: um botão com cara de link, com 44 px para o dedo.
const ELO =
  'inline-flex items-center gap-1.5 px-1 -mx-1 text-base font-semibold underline rounded-lg text-start min-h-11 underline-offset-4 text-n-blue-11 hover:text-n-blue-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11';

// O sinal: onde o chat foi visto. No mesmo site (www não conta), apareceu; em outro, a tela pergunta.
const vistoEm = computed(() => ondeFoiVisto(props.inbox));
const apareceu = computed(() => vistoNoMesmoSite(props.inbox));
// "Não, é o meu": o outro endereço sai da tela e a espera continua pelo site certo.
const recusados = ref([]);
const outro = computed(() =>
  vistoEm.value && !apareceu.value && !recusados.value.includes(vistoEm.value)
    ? vistoEm.value
    : ''
);

// 'MANDAR' (para quem cuida do site), 'EMAIL' (o e-mail dessa pessoa) ou 'EU' (os três passos de quem cuida sozinho).
// Do Pronto, "Eu mesmo coloco" chega aqui com `modo=eu`.
// O "Mandar de novo" por e-mail do Pronto volta direto para o e-mail de quem cuida do site.
const modoInicial = () => {
  if (route.query.modo === 'eu') return 'EU';
  return route.query.site === 'email' ? 'EMAIL' : 'MANDAR';
};
const modo = ref(modoInicial());
// '' | 'whatsapp' | 'email' | 'copiado': o que a pessoa já fez com o código. Vindo do Pronto ("Eu mesmo coloco"), o
// endereço traz o que ela já tinha feito. Quem volta para mandar de novo por e-mail recomeça o mandar: se o e-mail não
// abrir, o WhatsApp continua ali.
const JA_FEITO = ['whatsapp', 'email', 'copiado'];
const jaFeito = JA_FEITO.includes(route.query.site) ? route.query.site : '';
const mandou = ref(modo.value === 'EMAIL' ? '' : jaFeito);
const destinoDoEmail = ref('');

// Ela abriu o site (pelo botão ou voltando para a aba) e, meio minuto depois, nada: a tela diz o que conferir.
const naoApareceu = ref(false);
let conferencia = null;
// Conta só com a aba à vista: longe da aba, a espera não corre, e quem volta ganha a conferência de novo.
const conferirDaquiAPouco = () => {
  if (!mandou.value || apareceu.value) return;
  clearTimeout(conferencia);
  naoApareceu.value = false;
  conferencia = setTimeout(() => {
    if (!apareceu.value && document.visibilityState !== 'hidden')
      naoApareceu.value = true;
  }, 30 * 1000);
};
const pararConferencia = () => {
  if (document.visibilityState === 'hidden') clearTimeout(conferencia);
};
document.addEventListener('visibilitychange', pararConferencia);
onBeforeUnmount(() => {
  clearTimeout(conferencia);
  document.removeEventListener('visibilitychange', pararConferencia);
});

useSinalDoSite(() => props.inbox.id, {
  chegou: () => apareceu.value,
  aoVoltar: conferirDaquiAPouco,
});

// O que o servidor vê na página do site (#3930), só quando a tela já ia dizer que o chat não apareceu. O sinal do navegador
// vale mais: se o chat apareceu, aqui ou em outro endereço, não há diagnóstico.
const {
  estado: conferido,
  conferir: conferirSite,
  parar: pararDeConferirSite,
} = useConferenciaDoSite(() => props.inbox.id);
watch([naoApareceu, vistoEm, outro], () => {
  if (!naoApareceu.value || apareceu.value || outro.value)
    pararDeConferirSite();
  else conferirSite();
});
// Quantas vezes o código estava na página e o chat não apareceu: da segunda em diante, o aviso oferece ajuda.
const vezesNaPagina = ref(0);
watch(conferido, resultado => {
  if (!resultado || resultado === 'conferindo') return;
  ultimoVisto.value = resultado;
  vezesNaPagina.value =
    resultado === 'codigo_na_pagina' ? vezesNaPagina.value + 1 : 0;
});
// O que se viu é de um endereço só: trocado (aqui ou em outra aba), nada do antigo vale para o novo.
watch(site, () => {
  pararDeConferirSite();
  ultimoVisto.value = '';
  vezesNaPagina.value = 0;
});
const codigoNaPagina = computed(() => ultimoVisto.value === 'codigo_na_pagina');
// Com o código de outro canal no site, o botão que ela vê é o do outro chat: ver não quer dizer que deu certo.
const podeSeguirVendo = computed(
  () => naoApareceu.value && !codigoDeOutroCanal.value
);

const abrirSite = () => {
  window.open(linkDoSite.value, '_blank', 'noopener,noreferrer');
  conferirDaquiAPouco();
};

// Quem atende, levando o que aconteceu com o código até o Pronto.
const paraQuem = valor =>
  rotaDoPasso(
    { ...route, query: { ia: route.query.ia, site: valor || undefined } },
    ROTAS.QUEM
  );
// O que ela fez antes (vindo do Pronto) continua valendo enquanto não fizer de novo.
const seguir = computed(() => paraQuem(mandou.value || jaFeito));

// Mandar.
const mandarPeloWhatsapp = () => {
  abrirNoWhatsapp(mensagem.value);
  mandou.value = 'whatsapp';
  modo.value = 'MANDAR';
  naoApareceu.value = false;
};
// A pergunta vai por onde o código foi.
const perguntar = () => {
  const pergunta = tk('NAO_APARECEU.PERGUNTA', { site: site.value });
  if (mandou.value !== 'email') {
    abrirNoWhatsapp(pergunta);
    return;
  }
  abrirEmail(
    linkDoEmail({
      para: destinoDoEmail.value,
      assunto: assunto.value,
      corpo: pergunta,
    })
  );
};

const emailDeQuem = ref('');
const erroDoEmail = ref(false);
const verMensagem = ref(false);
const campoDoEmail = ref(null);
const abrirModoEmail = async () => {
  modo.value = 'EMAIL';
  erroDoEmail.value = false;
  await nextTick();
  campoDoEmail.value?.querySelector('input')?.focus();
};
const mandarPorEmail = () => {
  const destino = emailDeQuem.value.trim();
  if (!destino || !emailValido.$validator(destino)) {
    erroDoEmail.value = true;
    return;
  }
  abrirEmail(
    linkDoEmail({
      para: destino,
      assunto: assunto.value,
      corpo: mensagem.value,
    })
  );
  destinoDoEmail.value = destino;
  mandou.value = 'email';
  modo.value = 'MANDAR';
  naoApareceu.value = false;
};
const mandarDeNovo = () =>
  mandou.value === 'email' ? abrirModoEmail() : mandarPeloWhatsapp();

// Copiar: '' | 'COPIADO' | 'NAO_COPIOU'. Sem cópia, o caminho é o código no e-mail da própria pessoa.
const copia = ref('');
const copiaDaMensagem = ref('');
const mostrarCodigo = ref(false);
const avisoDaCopia = ref(null);
const copiarCodigo = async () => {
  try {
    await copyTextToClipboard(codigo.value);
    copia.value = 'COPIADO';
    if (!mandou.value) mandou.value = 'copiado';
  } catch {
    copia.value = 'NAO_COPIOU';
    modo.value = 'EU';
    // O aviso entra logo abaixo do botão; no celular, a tela desce até ele para o botão do e-mail aparecer.
    await nextTick();
    avisoDaCopia.value?.$el?.scrollIntoView?.({ block: 'center' });
  }
};
// Copiou e não achou onde colar: volta a mandar para alguém, com o WhatsApp e o e-mail na tela.
const mandarParaAlguem = () => {
  if (mandou.value === 'copiado') mandou.value = '';
  modo.value = 'MANDAR';
};
const copiarMensagem = async () => {
  try {
    await copyTextToClipboard(mensagem.value);
    copiaDaMensagem.value = 'COPIADO';
  } catch {
    copiaDaMensagem.value = 'NAO_COPIOU';
    verMensagem.value = true;
  }
};
// Depois do toque, a tela diz o que aconteceu: sem programa de e-mail, o "Mostrar o código" é a saída.
const mandouParaMim = ref(false);
const mandarParaMim = () => {
  abrirEmail(
    linkDoEmail({
      para: eu.value?.email || '',
      assunto: assunto.value,
      corpo: mensagem.value,
    })
  );
  mandouParaMim.value = true;
};

const comoColocar = () => {
  modo.value = 'EU';
  naoApareceu.value = false;
};

// "Apareceu em outro endereço": "Sim" troca o endereço do canal (e a tela fica verde); "Não" mantém e segue esperando.
const salvandoOutro = ref(false);
const falhaDoOutro = ref(false);
const salvarEndereco = url =>
  store.dispatch('inboxes/updateInbox', {
    id: props.inbox.id,
    formData: false,
    channel: { website_url: url },
  });
const usarOutro = async () => {
  salvandoOutro.value = true;
  falhaDoOutro.value = false;
  try {
    await salvarEndereco(props.inbox.site_last_seen_origin);
  } catch {
    falhaDoOutro.value = true;
  } finally {
    salvandoOutro.value = false;
  }
};
const recusarOutro = () => {
  recusados.value = [...recusados.value, outro.value];
  falhaDoOutro.value = false;
};

// "Endereço errado? Trocar": o campo, conferido como na parte 1.
const trocando = ref(false);
const novoEndereco = ref('');
const tentouTrocar = ref(false);
const salvandoTroca = ref(false);
const falhaDaTroca = ref(false);
const campoDaTroca = ref(null);
const diagnostico = ref(null);
const lidoNaTroca = computed(() => lerEndereco(novoEndereco.value));
const erroDaTroca = computed(() => {
  if (!tentouTrocar.value) return '';
  const { problema, site: doEmail } = lidoNaTroca.value;
  if (!problema) return '';
  return problema === 'EMAIL'
    ? t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.ENDERECO.EMAIL', {
        site: doEmail,
      })
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.ENDERECO.${problema}`);
});
// O campo abre com o endereço guardado inteiro (https, www, porta): só o que a pessoa mudar muda.
const enderecoGuardado = computed(() => {
  const guardado = props.inbox.website_url || site.value;
  return guardado.endsWith('/') ? guardado.slice(0, -1) : guardado;
});
const abrirTroca = async () => {
  novoEndereco.value = enderecoGuardado.value;
  tentouTrocar.value = false;
  falhaDaTroca.value = false;
  trocando.value = true;
  await nextTick();
  campoDaTroca.value?.querySelector('input')?.focus();
  // O "Salvar o endereço" fica abaixo do campo: com o aviso aberto, ele ficava fora da tela.
  campoDaTroca.value?.closest('form')?.scrollIntoView?.({ block: 'center' });
};
const salvarTroca = async () => {
  tentouTrocar.value = true;
  if (lidoNaTroca.value.problema) return;
  // Nada mudou no campo: nada a gravar (o endereço guardado mantém o https, o www e a porta de antes).
  if (novoEndereco.value.trim() === enderecoGuardado.value) {
    trocando.value = false;
    // Ela conferiu o endereço e ele está certo: o servidor tenta de novo, em vez de a tela ficar igual e muda.
    if (conferido.value) conferirSite();
    // O botão tocado saiu da tela: sem isto, quem usa o teclado volta ao começo da página.
    await nextTick();
    diagnostico.value?.$el?.focus?.();
    return;
  }
  salvandoTroca.value = true;
  falhaDaTroca.value = false;
  const jaConferia = naoApareceu.value;
  try {
    await salvarEndereco(lidoNaTroca.value.url);
    trocando.value = false;
    naoApareceu.value = false;
    // Era o endereço que estava errado: daqui a pouco, o novo também é conferido.
    if (jaConferia) conferirDaquiAPouco();
  } catch {
    falhaDaTroca.value = true;
  } finally {
    salvandoTroca.value = false;
  }
};

// O topo acompanha o que o servidor viu: com o código já na página, "falta o código chegar" seria mentira.
const TITULOS = {
  codigo_na_pagina: 'CONFERENCIA.NA_PAGINA.TOPO',
  codigo_de_outro_canal: 'CONFERENCIA.DE_OUTRO_CANAL.TOPO',
};
const APOIOS = {
  codigo_na_pagina: 'CONFERENCIA.NA_PAGINA.APOIO',
  codigo_de_outro_canal: 'CONFERENCIA.DE_OUTRO_CANAL.APOIO',
  nao_achamos: 'CONFERENCIA.NAO_ABRIU.APOIO',
  nao_abriu: 'CONFERENCIA.NAO_ABRIU.APOIO',
};
const titulo = computed(() => {
  if (apareceu.value) return tk('APARECEU.TITULO');
  // Ela já abriu o site: mandar abrir de novo não ajuda.
  return vezesNaPagina.value > 1
    ? tk('CONFERENCIA.NA_PAGINA.TOPO_DE_NOVO')
    : tk(TITULOS[ultimoVisto.value] || 'TITULO');
});
const apoio = computed(() =>
  apareceu.value
    ? tk('APARECEU.APOIO', { site: vistoEm.value || site.value })
    : tk(APOIOS[ultimoVisto.value] || 'APOIO', { site: site.value })
);
// Copiou, colou e o código está lá: os passos de colar saem, e o aviso fica no lugar deles.
const jaColou = computed(
  () => codigoNaPagina.value && copia.value === 'COPIADO'
);
// A espera diz só o que falta: com o código já na página, falta o chat aparecer.
const tituloDaEspera = computed(() =>
  tk(
    codigoNaPagina.value
      ? 'CONFERENCIA.NA_PAGINA.ESPERA_TITULO'
      : 'ESPERA.TITULO',
    { site: site.value }
  )
);
const textoDaEspera = computed(() => {
  if (codigoNaPagina.value) return tk('CONFERENCIA.NA_PAGINA.ESPERA_TEXTO');
  return tk(modo.value === 'EU' ? 'ESPERA.TEXTO_EU' : 'ESPERA.TEXTO');
});
const linhaDoMandado = computed(() => {
  if (mandou.value === 'email')
    return destinoDoEmail.value
      ? tk('MANDADO.EMAIL', { destino: destinoDoEmail.value })
      : tk('MANDADO.EMAIL_SEM_DESTINO');
  return mandou.value === 'whatsapp'
    ? tk('MANDADO.WHATSAPP')
    : tk('MANDADO.COPIADO');
});
// Já mandou e está no "mandar": a parte dela acabou, e "Continuar" é o botão principal.
const esperando = computed(() => modo.value === 'MANDAR' && !!mandou.value);
</script>

<template>
  <MolduraDaJornada
    :passo="apareceu ? 2 : 1"
    canal="website"
    :caixa-do-logo="inbox"
    :titulo="titulo"
  >
    <template #apoio>
      <p data-apoio-do-site>{{ apoio }}</p>
    </template>

    <section
      data-colocar-no-site
      :data-modo="apareceu ? 'APARECEU' : modo"
      class="flex flex-col gap-6 p-5 shadow-sm rounded-3xl bg-n-solid-1 ring-1 ring-inset ring-n-weak sm:p-8"
    >
      <AvisoDaJornada
        v-if="apareceu"
        data-apareceu
        tom="verde"
        :titulo="tk('APARECEU.AVISO')"
        :texto="tk('APARECEU.TEXTO')"
      >
        <template #acoes>
          <BotaoDaJornada
            data-escolher-quem-atende
            seta
            :para="paraQuem('')"
            :rotulo="tk('APARECEU.BOTAO')"
          />
        </template>
      </AvisoDaJornada>

      <template v-else>
        <AvisoDaJornada
          v-if="outro"
          data-outro-endereco
          tom="azul"
          icone="i-lucide-globe"
          :titulo="tk('OUTRO.TITULO', { outro })"
          :texto="
            falhaDoOutro
              ? tk('OUTRO.NAO_SALVOU')
              : tk('OUTRO.TEXTO', { site: site })
          "
        >
          <template #acoes>
            <BotaoDaJornada
              data-usar-outro-endereco
              secundario
              :carregando="salvandoOutro"
              :rotulo="tk('OUTRO.SIM')"
              @click="usarOutro"
            />
            <BotaoDaJornada
              data-manter-endereco
              secundario
              :rotulo="tk('OUTRO.NAO', { site: site })"
              @click="recusarOutro"
            />
          </template>
        </AvisoDaJornada>

        <!-- Mandar: a ação principal, antes de qualquer espera. -->
        <!-- Com a pergunta do outro endereço aberta, ela é o único foco: o "Mande o código" volta depois do "Não". -->
        <template v-if="modo === 'MANDAR' && !mandou && !outro">
          <div class="flex flex-col gap-1.5">
            <h2
              class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
            >
              {{ tk('MANDAR.TITULO') }}
            </h2>
            <p class="m-0 text-base leading-relaxed text-n-slate-11">
              {{ tk('MANDAR.TEXTO') }}
            </p>
          </div>
          <div class="flex flex-col sm:flex-row">
            <BotaoDaJornada
              data-mandar-pelo-whatsapp
              icone="i-ri-whatsapp-line"
              :rotulo="tm('PELO_WHATSAPP')"
              @click="mandarPeloWhatsapp"
            />
          </div>
          <p
            class="flex flex-wrap items-center m-0 text-base gap-x-3 text-n-slate-11"
          >
            <span class="hidden sm:inline">{{ tk('MANDAR.OU') }}</span>
            <button
              type="button"
              data-mandar-por-email
              :class="ELO"
              @click="abrirModoEmail"
            >
              {{ tm('POR_EMAIL') }}
            </button>
            <span aria-hidden="true">{{
              $t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.SEPARADOR')
            }}</span>
            <button
              type="button"
              data-copiar-codigo
              :class="ELO"
              @click="copiarCodigo"
            >
              {{ tk('MANDAR.COPIAR') }}
            </button>
          </p>
        </template>

        <!-- Mandar por e-mail: o e-mail da própria pessoa abre com a mensagem pronta; nada sai em nome da plataforma. -->
        <form
          v-else-if="modo === 'EMAIL'"
          data-modo-email
          novalidate
          class="flex flex-col gap-5"
          @submit.prevent="mandarPorEmail"
        >
          <div class="flex flex-col gap-1.5">
            <h2
              class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
            >
              {{ tk('EMAIL.TITULO') }}
            </h2>
            <p class="m-0 text-base leading-relaxed text-n-slate-11">
              {{ tk('EMAIL.TEXTO') }}
            </p>
          </div>
          <div ref="campoDoEmail" class="max-w-xl" data-email-de-quem>
            <Input
              id="colocar-no-site-email"
              v-model="emailDeQuem"
              type="email"
              custom-input-class="!h-11"
              autocomplete="email"
              :label="tm('EMAIL_DE_QUEM')"
              :placeholder="tm('EMAIL_EXEMPLO')"
              :message-type="erroDoEmail ? 'error' : 'info'"
              :aria-invalid="erroDoEmail ? 'true' : undefined"
              :aria-describedby="
                erroDoEmail ? 'colocar-no-site-email-erro' : undefined
              "
              @input="erroDoEmail = false"
            />
            <p
              v-if="erroDoEmail"
              id="colocar-no-site-email-erro"
              role="alert"
              class="m-0 mt-1.5 text-sm text-n-ruby-11"
            >
              {{ tm('EMAIL_INVALIDO') }}
            </p>
          </div>
          <div class="flex flex-col gap-3 sm:flex-row sm:items-center">
            <BotaoDaJornada
              data-abrir-email
              tipo="submit"
              icone="i-lucide-mail"
              :rotulo="tm('ABRIR_EMAIL')"
            />
            <button
              type="button"
              data-voltar-ao-mandar
              :class="ELO"
              class="self-start"
              @click="modo = 'MANDAR'"
            >
              {{ tk('EMAIL.VOLTAR') }}
            </button>
          </div>
          <div class="flex flex-col items-start gap-2">
            <button
              type="button"
              data-ver-mensagem
              :class="ELO"
              :aria-expanded="verMensagem"
              @click="verMensagem = !verMensagem"
            >
              {{ verMensagem ? tk('EMAIL.ESCONDER') : tm('VER_A_MENSAGEM') }}
            </button>
            <p
              v-if="verMensagem"
              data-mensagem-que-vai
              class="w-full p-4 m-0 text-sm leading-relaxed whitespace-pre-line break-words rounded-xl bg-n-alpha-2 text-n-slate-12"
            >
              {{ mensagemParaLer }}
            </p>
          </div>
        </form>

        <!-- Os três passos de quem cuida do site sozinho. -->
        <template v-else-if="modo === 'EU'">
          <div v-if="!jaColou" class="flex flex-col gap-1.5">
            <h2
              class="m-0 text-2xl font-semibold tracking-tight text-n-slate-12"
            >
              {{ tk('EU.TITULO') }}
            </h2>
            <p class="m-0 text-base leading-relaxed text-n-slate-11">
              {{ tk('EU.TEXTO') }}
            </p>
          </div>
          <ol
            v-if="!jaColou"
            data-tres-passos
            class="flex flex-col gap-3 p-0 m-0 list-none text-base leading-relaxed text-n-slate-12"
          >
            <li
              v-for="passo in [1, 2, 3]"
              :key="passo"
              class="flex items-start gap-3"
            >
              <span
                class="grid text-sm font-semibold rounded-full place-items-center size-7 shrink-0 bg-n-blue-3 text-n-blue-11"
                aria-hidden="true"
              >
                {{ passo }}
              </span>
              <span class="pt-0.5 min-w-0 break-words">
                <I18nT :keypath="`${CODIGO}.EU.PASSO_${passo}`" tag="span">
                  <template #titulo>
                    <b class="font-semibold">
                      {{ tk(`EU.PASSO_${passo}_TITULO`) }}
                    </b>
                  </template>
                  <template #fimDaPagina>
                    <code :class="TRECHO">{{ FIM_DA_PAGINA }}</code>
                  </template>
                </I18nT>
              </span>
            </li>
          </ol>
          <div v-if="!jaColou" class="flex flex-col sm:flex-row">
            <BotaoDaJornada
              data-copiar-o-codigo
              :secundario="copia === 'NAO_COPIOU' || naoApareceu"
              :icone="copia === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
              :rotulo="copia === 'COPIADO' ? tk('EU.COPIADO') : tk('EU.COPIAR')"
              @click="copiarCodigo"
            />
          </div>
          <AvisoDaJornada
            v-if="copia === 'NAO_COPIOU'"
            ref="avisoDaCopia"
            data-nao-copiou
            alerta
            icone="i-lucide-info"
            :titulo="tk('NAO_COPIOU.TITULO')"
            :texto="tk('NAO_COPIOU.TEXTO')"
          >
            <template #acoes>
              <BotaoDaJornada
                data-mandar-para-mim
                icone="i-lucide-mail"
                :rotulo="tk('NAO_COPIOU.PARA_MIM')"
                @click="mandarParaMim"
              />
              <button
                type="button"
                data-mostrar-codigo
                :class="ELO"
                class="self-start"
                :aria-expanded="mostrarCodigo"
                @click="mostrarCodigo = !mostrarCodigo"
              >
                {{ tk('NAO_COPIOU.MOSTRAR') }}
              </button>
              <p
                v-if="mandouParaMim"
                data-abriu-o-email
                role="status"
                class="m-0 text-sm text-n-slate-11"
              >
                {{ tk('NAO_COPIOU.ABRIU') }}
              </p>
            </template>
          </AvisoDaJornada>
          <pre
            v-if="copia === 'NAO_COPIOU' && mostrarCodigo"
            data-codigo-inteiro
            :aria-label="tk('NAO_COPIOU.ROTULO_DO_CODIGO')"
            tabindex="0"
            class="p-4 m-0 overflow-x-auto text-xs leading-relaxed rounded-xl select-all bg-n-alpha-2 text-n-slate-12"
          ><code>{{ codigo }}</code></pre>
          <template v-if="copia === 'COPIADO'">
            <DiagnosticoDoSite
              v-if="naoApareceu && conferido"
              ref="diagnostico"
              tabindex="-1"
              sozinho
              :estado="conferido"
              :site="site"
              :inbox="inbox"
              :de-novo="vezesNaPagina > 1"
              @abrir-site="abrirSite"
              @copiar-codigo="copiarCodigo"
              @conferir-endereco="abrirTroca"
            />
            <AvisoDaJornada
              v-else-if="naoApareceu"
              data-nao-apareceu
              icone="i-lucide-globe"
              :titulo="tk('NAO_APARECEU.TITULO', { site })"
              :texto="tk('NAO_APARECEU.TEXTO_EU')"
            >
              <template #acoes>
                <BotaoDaJornada
                  data-abrir-site
                  secundario
                  icone="i-lucide-external-link"
                  :rotulo="tk('NAO_APARECEU.ABRIR_DE_NOVO')"
                  @click="abrirSite"
                />
              </template>
            </AvisoDaJornada>
            <EstaVendoOChat v-if="podeSeguirVendo" :para="paraQuem('visto')" />
            <template v-if="!naoApareceu">
              <AvisoDaJornada
                data-espera
                tom="azul"
                icone="i-lucide-globe"
                :titulo="tituloDaEspera"
                :texto="textoDaEspera"
              />
              <div class="flex flex-col sm:flex-row">
                <BotaoDaJornada
                  data-abrir-site
                  secundario
                  icone="i-lucide-external-link"
                  :rotulo="tk('ESPERA.ABRIR_SITE')"
                  @click="abrirSite"
                />
              </div>
            </template>
          </template>
          <p v-if="!codigoNaPagina" class="m-0">
            <button
              type="button"
              data-mandar-para-alguem
              :class="ELO"
              @click="mandarParaAlguem"
            >
              {{ tk('EU.OUTRA_PESSOA') }}
            </button>
          </p>
        </template>

        <!-- Depois de mandar: o que foi feito vira uma linha, e a espera fica parada (nada gira). -->
        <template v-if="esperando">
          <!-- O ✓ fica na altura do texto, e os links de "Não abriu?" vão logo abaixo: no celular, nenhum ponto sobra no
          fim de uma linha. -->
          <div
            data-mandado
            role="status"
            class="flex flex-col m-0 text-base text-n-slate-12"
          >
            <p class="flex items-center gap-2 m-0 text-base">
              <span
                class="i-lucide-check size-5 shrink-0 text-n-teal-11"
                aria-hidden="true"
              />
              <b class="font-semibold">{{ linhaDoMandado }}</b>
            </p>
            <p
              v-if="mandou !== 'copiado' && !naoApareceu"
              class="flex flex-col items-start m-0 text-base sm:flex-row sm:items-center sm:gap-x-1.5 ps-7"
            >
              <span class="text-n-slate-11">
                {{ tk('MANDADO.NAO_ABRIU') }}
              </span>
              <span class="flex flex-wrap items-center gap-x-5 sm:gap-x-3">
                <button
                  type="button"
                  data-copiar-mensagem
                  :class="ELO"
                  @click="copiarMensagem"
                >
                  {{
                    copiaDaMensagem === 'COPIADO'
                      ? tk('MANDADO.MENSAGEM_COPIADA')
                      : tm('COPIAR_MENSAGEM')
                  }}
                </button>
                <span aria-hidden="true" class="hidden sm:inline">{{
                  $t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.SEPARADOR')
                }}</span>
                <button
                  type="button"
                  data-mandar-de-novo
                  :class="ELO"
                  @click="mandarDeNovo"
                >
                  {{ tk('MANDADO.MANDAR_DE_NOVO') }}
                </button>
              </span>
            </p>
          </div>
          <p
            v-if="copiaDaMensagem === 'NAO_COPIOU'"
            data-mensagem-para-selecionar
            class="p-4 m-0 text-sm leading-relaxed whitespace-pre-line break-words rounded-xl select-all bg-n-alpha-2 text-n-slate-12"
          >
            {{ mensagem }}
          </p>

          <template v-if="naoApareceu">
            <DiagnosticoDoSite
              v-if="conferido"
              ref="diagnostico"
              tabindex="-1"
              :estado="conferido"
              :site="site"
              :inbox="inbox"
              :de-novo="vezesNaPagina > 1"
              :sozinho="mandou === 'copiado'"
              :por-email="mandou === 'email'"
              @abrir-site="abrirSite"
              @mandar-codigo="mandarDeNovo"
              @copiar-codigo="copiarCodigo"
              @perguntar="perguntar"
              @conferir-endereco="abrirTroca"
            />
            <AvisoDaJornada
              v-else
              data-nao-apareceu
              icone="i-lucide-globe"
              :titulo="tk('NAO_APARECEU.TITULO', { site })"
              :texto="
                mandou === 'copiado'
                  ? tk('NAO_APARECEU.TEXTO_EU')
                  : tk('NAO_APARECEU.TEXTO')
              "
            >
              <template #acoes>
                <BotaoDaJornada
                  v-if="mandou !== 'copiado'"
                  data-perguntar
                  :icone="
                    mandou === 'email' ? 'i-lucide-mail' : 'i-ri-whatsapp-line'
                  "
                  :rotulo="tk('NAO_APARECEU.PERGUNTAR')"
                  @click="perguntar"
                />
                <button
                  type="button"
                  data-abrir-site
                  :class="ELO"
                  class="self-start sm:self-center"
                  @click="abrirSite"
                >
                  <span
                    class="i-lucide-external-link size-4"
                    aria-hidden="true"
                  />
                  {{ tk('NAO_APARECEU.ABRIR_DE_NOVO') }}
                </button>
              </template>
            </AvisoDaJornada>
            <EstaVendoOChat v-if="podeSeguirVendo" :para="paraQuem('visto')" />
            <div class="flex flex-col gap-2 sm:flex-row sm:items-center">
              <BotaoDaJornada
                data-continuar
                secundario
                seta
                :para="seguir"
                :rotulo="tk('NAO_APARECEU.SEM_ESPERAR')"
              />
              <small class="text-sm text-n-slate-11">
                {{ tk('NAO_APARECEU.SEM_ESPERAR_AJUDA') }}
              </small>
            </div>
          </template>
          <template v-else>
            <AvisoDaJornada
              data-espera
              tom="azul"
              icone="i-lucide-globe"
              :titulo="tituloDaEspera"
              :texto="textoDaEspera"
            />
            <div class="flex flex-col sm:flex-row">
              <BotaoDaJornada
                data-continuar
                seta
                :para="seguir"
                :rotulo="tk('CONTINUAR')"
              />
            </div>
          </template>
        </template>

        <!-- Trocar o endereço: o campo, conferido como na parte 1. -->
        <form
          v-if="trocando"
          data-trocar-endereco
          novalidate
          class="flex flex-col gap-3 pt-5 border-t border-n-weak"
          @submit.prevent="salvarTroca"
        >
          <div ref="campoDaTroca" class="max-w-xl">
            <Input
              id="colocar-no-site-troca"
              v-model="novoEndereco"
              custom-input-class="!h-11"
              autocomplete="url"
              inputmode="url"
              :label="$t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.ENDERECO.ROTULO')"
              :message-type="erroDaTroca ? 'error' : 'info'"
              :aria-invalid="erroDaTroca ? 'true' : undefined"
              aria-describedby="colocar-no-site-troca-ajuda"
            />
            <p
              id="colocar-no-site-troca-ajuda"
              :role="erroDaTroca || falhaDaTroca ? 'alert' : undefined"
              class="m-0 mt-1.5 text-sm"
              :class="
                erroDaTroca || falhaDaTroca
                  ? 'text-n-ruby-11'
                  : 'text-n-slate-11'
              "
            >
              {{
                erroDaTroca ||
                (falhaDaTroca
                  ? tk('TROCAR.NAO_SALVOU')
                  : $t('CANAIS_DE_ATENDIMENTO.CONECTAR.SITE.ENDERECO.AJUDA'))
              }}
            </p>
          </div>
          <div class="flex flex-col gap-3 sm:flex-row sm:items-center">
            <BotaoDaJornada
              data-salvar-endereco
              tipo="submit"
              secundario
              :carregando="salvandoTroca"
              :rotulo="tk('TROCAR.SALVAR')"
            />
            <button
              type="button"
              data-cancelar-troca
              :class="ELO"
              class="self-start sm:self-center"
              @click="trocando = false"
            >
              {{ tk('TROCAR.CANCELAR') }}
            </button>
          </div>
        </form>

        <div
          v-if="modo !== 'EMAIL'"
          data-rodape-do-site
          class="flex flex-col items-start gap-1 pt-5 border-t border-n-weak"
        >
          <button
            v-if="modo !== 'EU'"
            type="button"
            data-ver-como-colocar
            :class="ELO"
            @click="comoColocar"
          >
            {{ tk('RODAPE.EU') }}
          </button>
          <button
            v-if="!trocando && conferido !== 'nao_abriu'"
            type="button"
            data-trocar
            :class="ELO"
            class="break-words"
            @click="abrirTroca"
          >
            {{ tk('RODAPE.TROCAR', { site }) }}
          </button>
          <router-link
            v-if="!esperando"
            data-sem-pressa
            :to="seguir"
            :class="ELO"
          >
            {{
              codigoNaPagina
                ? tk('NAO_APARECEU.SEM_ESPERAR')
                : tk('RODAPE.SEM_PRESSA')
            }}
          </router-link>
        </div>
      </template>
    </section>
  </MolduraDaJornada>
</template>
