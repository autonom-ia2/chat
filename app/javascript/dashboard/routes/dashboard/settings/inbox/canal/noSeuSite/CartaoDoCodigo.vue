<script setup>
// #3669 — "Colocar o chat no seu site": o topo da parte. Um toque manda o código para quem cuida do site pelo WhatsApp da
// própria pessoa (ela escolhe o contato lá, sem digitar número); e-mail e copiar ficam ao lado. Nada sai em nome da
// plataforma. A plataforma ainda não sabe se o chat já carregou no site (#3687): o cartão não afirma nem que está, nem que
// não está, e leva a pessoa a abrir o site e conferir.
// O botão do chat (canto, jeito e texto) vai escrito no próprio código e fica só neste navegador (#3753). Por isso mora
// aqui, recolhido: mudou, o cartão oferece mandar o código de novo na hora.
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { email as emailValido } from '@vuelidate/validators';
import { useMapGetter } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import { abrirEmail } from '../../canais/adicionar/abrirEmail';
import BotaoMaisOpcoes from './BotaoMaisOpcoes.vue';
import EscolhaEmCartoes from './EscolhaEmCartoes.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';
import { codigoComBotao, linkDoEmail, linkDoWhatsapp } from './codigoDoSite';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
  // Um erro de salvar está à vista em algum cartão: o "Tentar de novo" dele é o azul da vez.
  haErroDeSalvar: { type: Boolean, default: false },
});

// { position, type, launcherTitle }: fica neste navegador e vai escrito no código (#3753).
const botao = defineModel('botao', { type: Object, required: true });
// Mudou o botão nesta visita: o site só mostra assim depois do código novo. A prévia ao lado avisa.
const mudouOBotao = defineModel('mudouOBotao', {
  type: Boolean,
  default: false,
});

const { t } = useI18n();
const id = useId();
const getAccount = useMapGetter('accounts/getAccount');
const accountId = useMapGetter('getCurrentAccountId');
const endereco = useSalvarNoCanal(() => props.inbox.id);

const codigo = computed(() =>
  codigoComBotao(
    props.inbox.web_widget_script,
    t('INBOX_MGMT.WIDGET_BUILDER.SCRIPT_SETTINGS', {
      options: JSON.stringify(botao.value),
    })
  )
);
const site = computed(() => props.inbox.website_url || '');
// O site como link: quem escreveu sem "https://" também abre.
const linkDoSite = computed(() => {
  if (!site.value) return '';
  return site.value.startsWith('http') ? site.value : `https://${site.value}`;
});
// Na tela, só o domínio ("lojaexemplo.com.br"): o "https://" não diz nada à pessoa e roubava o espaço no celular.
const dominio = computed(() => {
  try {
    return new URL(linkDoSite.value).host;
  } catch {
    return site.value;
  }
});

// Copiar: '' | 'COPIADO' | 'NAO_COPIOU'. Sem cópia, o código aparece inteiro, para selecionar à mão.
const copia = ref('');
const copiaDaMensagem = ref('');
const resultados = { codigo: copia, mensagem: copiaDaMensagem };
// Um tempo por botão: copiar a mensagem não prende o "Copiado" do código.
const voltas = {};
const copiar = async (texto, qual) => {
  const resultado = resultados[qual];
  try {
    await copyTextToClipboard(texto);
    resultado.value = 'COPIADO';
    clearTimeout(voltas[qual]);
    voltas[qual] = setTimeout(() => {
      if (resultado.value === 'COPIADO') resultado.value = '';
    }, 4000);
  } catch {
    resultado.value = 'NAO_COPIOU';
  }
};
onBeforeUnmount(() => Object.values(voltas).forEach(clearTimeout));

// O endereço do site.
const trocandoSite = ref(false);
const novoSite = ref('');
const erroDoSite = ref(false);
// O que some ao abrir o formulário e a gaveta leva o foco junto, para quem usa teclado ou leitor de tela não se perder.
const campoDoSite = ref(null);
const campoDoEmail = ref(null);
const botaoWhatsapp = ref(null);
const abrirTrocaDoSite = async () => {
  novoSite.value = site.value;
  erroDoSite.value = false;
  trocandoSite.value = true;
  await nextTick();
  campoDoSite.value?.focus();
};
const salvarSite = async () => {
  const valor = novoSite.value.trim();
  if (!valor) {
    erroDoSite.value = true;
    return;
  }
  const antes = site.value;
  const salvou = await endereco.salvar(
    { channel: { website_url: valor } },
    { channel: { website_url: antes } }
  );
  if (salvou) trocandoSite.value = false;
};

// Com o formulário aberto, tentar de novo manda o que está no campo agora (a pessoa pode ter corrigido o endereço).
const tentarSiteDeNovo = () =>
  trocandoSite.value ? salvarSite() : endereco.tentarDeNovo();

// Desistiu do endereço que não salvou: o erro dele sai junto, e nada fica oferecendo tentar o que foi cancelado.
const cancelarTrocaDoSite = () => {
  trocandoSite.value = false;
  if (endereco.estado.value === 'erro') endereco.estado.value = '';
};

// O botão do chat no site.
const opcoesDoCanto = computed(() => [
  {
    valor: 'left',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.ESQUERDA'),
  },
  {
    valor: 'right',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.DIREITA'),
  },
]);
const opcoesDoJeito = computed(() => [
  {
    valor: 'standard',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.REDONDO'),
    apoio: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.REDONDO_APOIO'),
  },
  {
    valor: 'expanded_bubble',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.COM_TEXTO'),
    apoio: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.COM_TEXTO_APOIO'),
  },
]);
// "Ajustes do código": o endereço do site e o botão do chat, recolhidos num lugar só.
const abrirAjustes = ref(false);
// Com o endereço sem salvar, os ajustes não se recolhem: o erro e o "Tentar de novo" não somem com eles.
const ajustesAbertos = computed({
  get: () => abrirAjustes.value || endereco.estado.value === 'erro',
  set: aberto => {
    abrirAjustes.value = aberto;
  },
});
const resumoDosAjustes = computed(() =>
  [
    dominio.value,
    opcoesDoCanto.value.find(opcao => opcao.valor === botao.value.position)
      ?.rotulo,
    opcoesDoJeito.value.find(opcao => opcao.valor === botao.value.type)?.rotulo,
  ]
    .filter(Boolean)
    .join(' · ')
);
const mudarBotao = (campo, valor) => {
  if (props.travada) return;
  botao.value = { ...botao.value, [campo]: valor };
  mudouOBotao.value = true;
};

const empresa = computed(
  () => getAccount.value(accountId.value)?.name || props.inbox.name || ''
);
// A marca do fim da página vai como valor: escrita no texto traduzido, o i18n a trata como HTML.
const FIM_DA_PAGINA = '</body>';
const mensagemCom = trecho =>
  t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.MENSAGEM', {
    empresa: empresa.value,
    site: site.value,
    codigo: trecho,
    fimDaPagina: FIM_DA_PAGINA,
  });
// A que vai, com o código inteiro; e a que a tela mostra, com o lugar do código marcado (o código assusta e é longo).
const mensagem = computed(() => mensagemCom(codigo.value.trim()));
const mensagemParaLer = computed(() =>
  mensagemCom(t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.CODIGO_VAI_AQUI'))
);

// '' | 'whatsapp' | 'email': por onde a mensagem foi aberta por último.
const abriu = ref('');
const porEmail = ref(false);
const verMensagem = ref(false);
const emailDeQuem = ref('');
const erroDoEmail = ref(false);
watch(emailDeQuem, () => {
  erroDoEmail.value = false;
});

// Com "noopener" o navegador não diz se abriu: a frase de depois diz o que fazer se não abriu.
const mandarPeloWhatsapp = () => {
  window.open(linkDoWhatsapp(mensagem.value), '_blank', 'noopener,noreferrer');
  abriu.value = 'whatsapp';
  mudouOBotao.value = false;
};

const abrirEmailDeQuem = async () => {
  porEmail.value = true;
  abriu.value = '';
  await nextTick();
  campoDoEmail.value?.focus();
};
const fecharEmail = async () => {
  porEmail.value = false;
  erroDoEmail.value = false;
  await nextTick();
  botaoWhatsapp.value?.$el?.focus();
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
      assunto: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ASSUNTO', {
        empresa: empresa.value,
      }),
      corpo: mensagem.value,
    })
  );
  abriu.value = 'email';
  porEmail.value = false;
  mudouOBotao.value = false;
};
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm sm:p-7 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-blue-6 dark:ring-n-blue-7"
    data-cartao="codigo"
    :aria-labelledby="`${id}-titulo`"
  >
    <div class="flex items-start gap-4">
      <span
        class="hidden sm:grid place-items-center size-12 shrink-0 rounded-xl bg-n-blue-3 text-n-blue-11"
        aria-hidden="true"
      >
        <span class="i-lucide-globe size-6" />
      </span>
      <header class="flex flex-col gap-1.5 min-w-0">
        <h3
          :id="`${id}-titulo`"
          class="m-0 text-xl font-semibold tracking-tight text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.TITULO') }}
        </h3>
        <p class="m-0 text-base text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.APOIO') }}
        </p>
      </header>
    </div>

    <!-- O objetivo da parte, em um toque: o WhatsApp de quem usa abre com a mensagem pronta, e ela escolhe o contato. -->
    <div
      class="flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center"
      data-acoes-do-codigo
    >
      <!-- Um primário por vez: com o e-mail aberto ou o aviso do botão à vista, o WhatsApp cede o destaque. -->
      <BotaoDaJornada
        ref="botaoWhatsapp"
        :secundario="
          porEmail || (ajustesAbertos && mudouOBotao) || haErroDeSalvar
        "
        icone="i-ri-whatsapp-line"
        data-mandar-whatsapp
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.PELO_WHATSAPP')"
        @click="mandarPeloWhatsapp"
      />
      <button
        type="button"
        class="inline-flex items-center justify-center gap-2 px-5 text-base font-semibold transition rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        data-copiar-codigo
        @click="copiar(codigo, 'codigo')"
      >
        <span
          :class="copia === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
          class="size-5"
          aria-hidden="true"
        />
        {{
          copia === 'COPIADO'
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIADO')
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIAR')
        }}
      </button>
      <button
        v-if="!porEmail"
        type="button"
        class="px-2 -mx-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
        data-abrir-email
        @click="abrirEmailDeQuem"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.POR_EMAIL') }}
      </button>
    </div>

    <p
      v-if="copia"
      role="status"
      class="m-0 -mt-2 text-sm text-n-slate-11"
      data-resultado-da-copia
    >
      {{
        copia === 'COPIADO'
          ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIADO_APOIO')
          : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.NAO_COPIOU')
      }}
    </p>
    <pre
      v-if="copia === 'NAO_COPIOU'"
      class="p-4 m-0 overflow-auto text-sm rounded-xl max-h-60 bg-n-alpha-1 text-n-slate-12 whitespace-pre-wrap break-all select-all"
      data-codigo-inteiro
    ><code>{{ codigo }}</code></pre>

    <!-- Por e-mail: só o endereço de quem cuida do site. -->
    <form
      v-if="porEmail"
      class="flex flex-col gap-3 p-4 rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-gaveta-mandar
      @submit.prevent="mandarPorEmail"
    >
      <label :for="`${id}-email`" class="text-sm font-semibold text-n-slate-12">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_DE_QUEM') }}
      </label>
      <input
        :id="`${id}-email`"
        ref="campoDoEmail"
        v-model="emailDeQuem"
        type="email"
        autocomplete="email"
        inputmode="email"
        :aria-invalid="erroDoEmail || undefined"
        :aria-describedby="erroDoEmail ? `${id}-email-erro` : undefined"
        :placeholder="
          $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_EXEMPLO')
        "
        class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9 aria-[invalid=true]:ring-2 aria-[invalid=true]:ring-n-ruby-9"
        data-email-de-quem
      />
      <p
        v-if="erroDoEmail"
        :id="`${id}-email-erro`"
        class="m-0 text-sm text-n-ruby-11"
        data-erro-do-destino
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_INVALIDO') }}
      </p>
      <div data-mensagem-que-vai>
        <BotaoMaisOpcoes
          v-model="verMensagem"
          :controla="`${id}-mensagem`"
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.VER_A_MENSAGEM')"
        />
        <p
          v-if="verMensagem"
          :id="`${id}-mensagem`"
          class="p-3 m-0 text-sm whitespace-pre-wrap break-words rounded-lg bg-n-alpha-1 text-n-slate-12"
        >
          {{ mensagemParaLer }}
        </p>
      </div>
      <div class="flex flex-wrap items-center gap-3">
        <BotaoDaJornada
          tipo="submit"
          icone="i-lucide-mail"
          data-mandar
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIR_EMAIL')"
        />
        <button
          type="button"
          class="px-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          data-fechar-mandar
          @click="fecharEmail"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CANCELAR') }}
        </button>
      </div>
    </form>

    <!-- Abriu: o que falta é a pessoa tocar em Enviar lá. Se não abriu, a mensagem inteira está a um toque. -->
    <div
      v-if="abriu"
      role="status"
      class="flex flex-col items-start gap-2 p-4 rounded-xl bg-n-teal-3"
      data-abriu
    >
      <p
        class="flex items-start gap-2 m-0 text-sm font-semibold text-n-slate-12"
      >
        <span
          class="i-lucide-check size-4 shrink-0 mt-0.5 text-n-teal-11"
          aria-hidden="true"
        />
        {{
          abriu === 'email'
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIU_EMAIL', {
                destino: emailDeQuem.trim(),
              })
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIU_WHATSAPP')
        }}
      </p>
      <p class="m-0 text-sm text-n-slate-11">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.SE_NAO_ABRIU') }}
      </p>
      <button
        type="button"
        class="inline-flex items-center gap-2 px-3 text-sm font-semibold transition min-h-11 rounded-xl text-n-blue-11 ring-1 ring-inset ring-n-blue-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-blue-11"
        data-copiar-mensagem
        @click="copiar(mensagem, 'mensagem')"
      >
        <span
          :class="
            copiaDaMensagem === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'
          "
          class="size-4"
          aria-hidden="true"
        />
        {{
          copiaDaMensagem === 'COPIADO'
            ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.MENSAGEM_COPIADA')
            : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.COPIAR_MENSAGEM')
        }}
      </button>
      <p
        v-if="copiaDaMensagem === 'NAO_COPIOU'"
        class="m-0 text-sm text-n-slate-11"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.NAO_COPIOU') }}
      </p>
      <pre
        v-if="copiaDaMensagem === 'NAO_COPIOU'"
        class="w-full p-3 m-0 overflow-auto text-sm rounded-lg max-h-60 bg-n-solid-1 text-n-slate-12 whitespace-pre-wrap break-all select-all"
      ><code>{{ mensagem }}</code></pre>
    </div>

    <!-- Conferir: a plataforma ainda não sabe se o chat carregou no site (#3687); a pessoa abre e vê. -->
    <p
      class="grid grid-cols-[auto_1fr] items-baseline m-0 text-sm gap-x-2 text-n-slate-11 pt-4 border-t border-n-weak"
      data-conferir
    >
      <span
        class="i-lucide-globe size-4 translate-y-0.5 text-n-slate-11"
        aria-hidden="true"
      />
      <span>
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.CONFERIR') }}
        <a
          v-if="linkDoSite"
          :href="linkDoSite"
          target="_blank"
          rel="noopener noreferrer"
          class="inline px-1 py-3 -mx-1 font-semibold underline rounded-lg whitespace-nowrap text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          data-abrir-site
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ABRIR_SITE') }}
        </a>
      </span>
    </p>

    <!-- Ajustes do código: raros, recolhidos. O endereço do site e o botão do chat, que vai escrito no código. -->
    <div class="-mt-3">
      <BotaoMaisOpcoes
        v-model="ajustesAbertos"
        :fixo="endereco.estado.value === 'erro'"
        :controla="`${id}-ajustes`"
        :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.AJUSTES')"
        :resumo="resumoDosAjustes"
      />
      <div
        v-if="ajustesAbertos"
        :id="`${id}-ajustes`"
        class="flex flex-col gap-6 pt-2"
        data-ajustes-do-codigo
      >
        <div class="flex flex-col gap-2" data-site-do-canal>
          <div
            v-if="!trocandoSite"
            class="flex flex-col gap-1 sm:flex-row sm:items-center sm:gap-3"
            data-site
          >
            <p class="flex-1 min-w-0 m-0 text-sm text-n-slate-11">
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SEU_SITE') }}
              <strong class="font-semibold break-all text-n-slate-12">
                {{
                  dominio ||
                  $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SEM_SITE')
                }}
              </strong>
            </p>
            <button
              v-if="!travada"
              type="button"
              class="self-start px-1 text-sm font-semibold underline rounded-lg shrink-0 min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
              data-trocar-site
              @click="abrirTrocaDoSite"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.TROCAR_SITE') }}
            </button>
          </div>
          <form
            v-else
            class="flex flex-col gap-2"
            data-trocando-site
            @submit.prevent="salvarSite"
          >
            <label
              :for="`${id}-site`"
              class="text-sm font-semibold text-n-slate-12"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ENDERECO') }}
            </label>
            <input
              :id="`${id}-site`"
              ref="campoDoSite"
              v-model="novoSite"
              type="text"
              inputmode="url"
              autocomplete="url"
              :aria-invalid="erroDoSite || undefined"
              :aria-describedby="erroDoSite ? `${id}-site-erro` : undefined"
              :placeholder="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ENDERECO_EXEMPLO')
              "
              class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
            />
            <p
              v-if="erroDoSite"
              :id="`${id}-site-erro`"
              class="m-0 text-sm text-n-ruby-11"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ENDERECO_VAZIO') }}
            </p>
            <div class="flex flex-wrap items-center gap-3">
              <!-- Com erro à vista, quem salva é o "Tentar de novo" dele: dois botões para a mesma coisa confundem. -->
              <BotaoDaJornada
                v-if="endereco.estado.value !== 'erro'"
                tipo="submit"
                :rotulo="
                  $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SALVAR_SITE')
                "
                :carregando="endereco.estado.value === 'salvando'"
              />
              <button
                type="button"
                class="px-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
                @click="cancelarTrocaDoSite"
              >
                {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CANCELAR') }}
              </button>
            </div>
          </form>
          <SalvoDesfazer
            v-if="
              !travada &&
              endereco.estado.value &&
              endereco.estado.value !== 'salvando'
            "
            :estado="endereco.estado.value"
            :o-que="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ENDERECO')"
            :texto-do-erro="
              trocandoSite && dominio
                ? $t(
                    'CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.ENDERECO_NAO_SALVOU',
                    { antes: dominio }
                  )
                : ''
            "
            :falhas="endereco.falhas.value"
            :inbox="inbox"
            :pode-desfazer="endereco.podeDesfazer()"
            @desfazer="endereco.desfazer"
            @tentar-de-novo="tentarSiteDeNovo"
          />
        </div>

        <div
          class="flex flex-col gap-4 pt-5 border-t border-n-weak"
          data-botao-do-chat
        >
          <h4 class="m-0 text-base font-semibold text-n-slate-12">
            {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TITULO') }}
          </h4>
          <p class="m-0 text-sm text-n-slate-11">
            {{
              travada
                ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.APOIO_SO_VER')
                : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.APOIO')
            }}
          </p>
          <EscolhaEmCartoes
            :model-value="botao.position"
            :legenda="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.ONDE')"
            :opcoes="opcoesDoCanto"
            :travada="travada"
            data-onde
            @update:model-value="mudarBotao('position', $event)"
          />
          <EscolhaEmCartoes
            :model-value="botao.type"
            :legenda="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.JEITO')"
            :opcoes="opcoesDoJeito"
            :travada="travada"
            data-jeito
            @update:model-value="mudarBotao('type', $event)"
          />
          <div
            v-if="botao.type === 'expanded_bubble'"
            class="flex flex-col gap-2"
          >
            <label
              :for="`${id}-texto-do-botao`"
              class="text-sm font-semibold text-n-slate-12"
            >
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TEXTO') }}
            </label>
            <input
              :id="`${id}-texto-do-botao`"
              :value="botao.launcherTitle"
              type="text"
              maxlength="40"
              :readonly="travada"
              :placeholder="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.TEXTO_EXEMPLO')
              "
              class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9 read-only:bg-n-alpha-1"
              data-texto-do-botao
              @input="mudarBotao('launcherTitle', $event.target.value)"
            />
          </div>
          <div
            v-if="mudouOBotao"
            role="status"
            class="flex flex-col items-start gap-3 p-4 rounded-xl bg-n-amber-2"
            data-cole-de-novo
          >
            <p class="flex items-start gap-2 m-0 text-sm text-n-slate-12">
              <span
                class="i-lucide-refresh-cw size-4 shrink-0 mt-0.5 text-n-amber-11"
                aria-hidden="true"
              />
              {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.COLE_DE_NOVO') }}
            </p>
            <BotaoDaJornada
              icone="i-ri-whatsapp-line"
              data-mandar-de-novo
              :rotulo="
                $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.MANDAR_DE_NOVO')
              "
              @click="mandarPeloWhatsapp"
            />
          </div>
        </div>
      </div>
    </div>
  </section>
</template>
