<script setup>
// #3669 — "Colocar o chat no seu site": o código para colar, o botão do chat (que vai escrito no código) e o caminho de
// mandar o código para quem cuida do site. A plataforma ainda não sabe se o chat já carregou no site (#3687): o cartão
// não afirma nem que está, nem que não está, e diz como a pessoa confere.
// Mandar abre o e-mail ou o WhatsApp da própria pessoa com a mensagem pronta (nada sai em nome da plataforma). Como o
// programa pode não abrir, a mensagem inteira fica a um toque de "Copiar".
import { computed, nextTick, onBeforeUnmount, ref, useId, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { email as emailValido } from '@vuelidate/validators';
import { useMapGetter } from 'dashboard/composables/store';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import CampoDeTelefone from 'dashboard/components-next/conversa-canal/mais/CampoDeTelefone.vue';
import BotaoDaJornada from '../../canais/conectar/BotaoDaJornada.vue';
import { abrirEmail } from '../../canais/adicionar/abrirEmail';
import EscolhaEmCartoes from './EscolhaEmCartoes.vue';
import SalvoDesfazer from './SalvoDesfazer.vue';
import { useSalvarNoCanal } from './useSalvarNoCanal';
import { codigoComBotao, linkDoEmail, linkDoWhatsapp } from './codigoDoSite';

const props = defineProps({
  inbox: { type: Object, required: true },
  travada: { type: Boolean, default: false },
});

// { position, type, launcherTitle }: fica neste navegador e vai escrito no código (#3753).
const botao = defineModel('botao', { type: Object, required: true });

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
// O botão some ao abrir o formulário e a gaveta: o foco vai junto, para quem usa teclado ou leitor de tela não se perder.
const campoDoSite = ref(null);
const tituloDaGaveta = ref(null);
const botaoMandar = ref(null);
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
const mudouOBotao = ref(false);
const mudarBotao = (campo, valor) => {
  if (props.travada) return;
  botao.value = { ...botao.value, [campo]: valor };
  mudouOBotao.value = true;
};

// Mandar para quem cuida do site.
const mandando = ref(false);
const meio = ref('email');
const emailDeQuem = ref('');
const whatsappDeQuem = ref('');
const erroDoDestino = ref('');
// '' | 'ABRIU': o e-mail ou o WhatsApp foi chamado com a mensagem pronta.
const envio = ref('');

const opcoesDoMeio = computed(() => [
  {
    valor: 'email',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL'),
    apoio: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_APOIO'),
  },
  {
    valor: 'whatsapp',
    rotulo: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.WHATSAPP'),
    apoio: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.WHATSAPP_APOIO'),
  },
]);
watch([meio, emailDeQuem, whatsappDeQuem], () => {
  erroDoDestino.value = '';
  envio.value = '';
});

const empresa = computed(
  () => getAccount.value(accountId.value)?.name || props.inbox.name || ''
);
// A marca do fim da página vai como valor: escrita no texto traduzido, o i18n a trata como HTML.
const FIM_DA_PAGINA = '</body>';
const mensagem = computed(() =>
  t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.MENSAGEM', {
    empresa: empresa.value,
    site: site.value,
    codigo: codigo.value.trim(),
    fimDaPagina: FIM_DA_PAGINA,
  })
);

const abrirGaveta = async () => {
  mandando.value = true;
  envio.value = '';
  await nextTick();
  tituloDaGaveta.value?.focus();
};
const fecharGaveta = async () => {
  mandando.value = false;
  envio.value = '';
  erroDoDestino.value = '';
  await nextTick();
  botaoMandar.value?.$el?.focus();
};

const mandar = () => {
  if (meio.value === 'email') {
    const destino = emailDeQuem.value.trim();
    if (!destino || !emailValido.$validator(destino)) {
      erroDoDestino.value = t(
        'CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_INVALIDO'
      );
      return;
    }
    abrirEmail(
      linkDoEmail({
        para: emailDeQuem.value,
        assunto: t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ASSUNTO', {
          empresa: empresa.value,
        }),
        corpo: mensagem.value,
      })
    );
    envio.value = 'ABRIU';
    return;
  }
  if (!whatsappDeQuem.value) {
    erroDoDestino.value = t(
      'CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.WHATSAPP_INVALIDO'
    );
    return;
  }
  // Com "noopener" o navegador não diz se abriu: a frase de depois diz o que fazer se não abriu.
  window.open(
    linkDoWhatsapp({ numero: whatsappDeQuem.value, texto: mensagem.value }),
    '_blank',
    'noopener,noreferrer'
  );
  envio.value = 'ABRIU';
};

const destinoEscrito = computed(() =>
  meio.value === 'email' ? emailDeQuem.value.trim() : whatsappDeQuem.value
);
</script>

<template>
  <section
    class="flex flex-col gap-5 p-5 shadow-sm sm:p-6 rounded-2xl bg-n-solid-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
    data-cartao="codigo"
    :aria-labelledby="`${id}-titulo`"
  >
    <header class="flex flex-col gap-1">
      <h3
        :id="`${id}-titulo`"
        class="m-0 text-lg font-semibold text-n-slate-12"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.TITULO') }}
      </h3>
      <p class="m-0 text-sm text-n-slate-11">
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.APOIO') }}
      </p>
    </header>

    <!-- O site onde o chat vai. -->
    <div
      v-if="!trocandoSite"
      class="flex flex-wrap items-center gap-x-3 gap-y-1"
      data-site
    >
      <span class="inline-flex items-center gap-2 text-sm text-n-slate-11">
        <span class="i-lucide-globe size-4" aria-hidden="true" />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SEU_SITE') }}
        <strong class="font-semibold text-n-slate-12 break-all">
          {{ site || $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SEM_SITE') }}
        </strong>
      </span>
      <button
        v-if="!travada"
        type="button"
        class="px-1 text-sm font-semibold underline rounded-lg min-h-11 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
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
      <label :for="`${id}-site`" class="text-sm font-semibold text-n-slate-12">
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
        <BotaoDaJornada
          tipo="submit"
          :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.SALVAR_SITE')"
          :carregando="endereco.estado.value === 'salvando'"
        />
        <button
          type="button"
          class="px-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          @click="trocandoSite = false"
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
      :falhas="endereco.falhas.value"
      :inbox="inbox"
      :pode-desfazer="endereco.podeDesfazer()"
      @desfazer="endereco.desfazer"
      @tentar-de-novo="endereco.tentarDeNovo"
    />

    <!-- O código. -->
    <div class="flex flex-col gap-2">
      <div
        class="flex flex-col items-stretch gap-2 p-1.5 sm:flex-row sm:items-center rounded-xl bg-n-alpha-1 ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
        data-codigo-numa-linha
      >
        <!-- O código de verdade vai no Copiar e no Mandar; aqui, só o nome dele, sem o texto técnico. -->
        <span
          class="inline-flex items-center flex-1 min-w-0 gap-2 px-2 py-2 text-sm font-semibold sm:py-0 text-n-slate-12"
        >
          <span
            class="i-lucide-code-xml size-4 shrink-0 text-n-slate-11"
            aria-hidden="true"
          />
          <span class="truncate">
            {{
              $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.RESUMO', {
                nome: empresa,
              })
            }}
          </span>
        </span>
        <button
          type="button"
          class="inline-flex items-center justify-center gap-2 px-4 text-sm font-semibold transition shrink-0 rounded-lg min-h-11 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          data-copiar-codigo
          @click="copiar(codigo, 'codigo')"
        >
          <span
            :class="copia === 'COPIADO' ? 'i-lucide-check' : 'i-lucide-copy'"
            class="size-4"
            aria-hidden="true"
          />
          {{
            copia === 'COPIADO'
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIADO')
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIAR')
          }}
        </button>
      </div>
      <p role="status" class="m-0 text-sm text-n-slate-11 empty:hidden">
        <template v-if="copia === 'COPIADO'">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.COPIADO_APOIO') }}
        </template>
        <template v-else-if="copia === 'NAO_COPIOU'">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CODIGO.NAO_COPIOU') }}
        </template>
      </p>
      <pre
        v-if="copia === 'NAO_COPIOU'"
        class="p-4 m-0 overflow-auto text-sm rounded-xl max-h-60 bg-n-alpha-1 text-n-slate-12 whitespace-pre-wrap break-all select-all"
        data-codigo-inteiro
      ><code>{{ codigo }}</code></pre>
    </div>

    <!-- O botão do chat no site: vai escrito no código. -->
    <div
      class="flex flex-col gap-4 p-4 rounded-xl bg-n-alpha-1"
      data-botao-do-chat
    >
      <div class="flex flex-col gap-1">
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
      </div>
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
      <div v-if="botao.type === 'expanded_bubble'" class="flex flex-col gap-2">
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
      <p
        v-if="mudouOBotao"
        role="status"
        class="flex items-start gap-2 m-0 text-sm text-n-amber-11"
        data-cole-de-novo
      >
        <span
          class="i-lucide-refresh-cw size-4 shrink-0 mt-0.5"
          aria-hidden="true"
        />
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.BOTAO.COLE_DE_NOVO') }}
      </p>
    </div>

    <!-- Mandar para quem cuida do site. -->
    <BotaoDaJornada
      v-if="!mandando"
      ref="botaoMandar"
      icone="i-lucide-send"
      class="self-start"
      data-abrir-mandar
      :rotulo="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIR')"
      @click="abrirGaveta"
    />
    <div
      v-else
      class="flex flex-col gap-4 p-4 rounded-xl ring-1 ring-inset ring-n-weak dark:ring-n-slate-6"
      data-gaveta-mandar
    >
      <h4
        ref="tituloDaGaveta"
        tabindex="-1"
        class="m-0 text-base font-semibold text-n-slate-12 focus:outline-none"
      >
        {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIR') }}
      </h4>
      <EscolhaEmCartoes
        v-model="meio"
        :legenda="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.POR')"
        :opcoes="opcoesDoMeio"
        data-meio
      />
      <div v-if="meio === 'email'" class="flex flex-col gap-2">
        <label
          :for="`${id}-email`"
          class="text-sm font-semibold text-n-slate-12"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_DE_QUEM') }}
        </label>
        <input
          :id="`${id}-email`"
          v-model="emailDeQuem"
          type="email"
          autocomplete="email"
          inputmode="email"
          :aria-invalid="Boolean(erroDoDestino) || undefined"
          :aria-describedby="erroDoDestino ? `${id}-destino-erro` : undefined"
          :placeholder="
            $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.EMAIL_EXEMPLO')
          "
          class="reset-base w-full px-4 mb-0 text-base rounded-xl min-h-12 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-slate-7 border-0 focus:ring-2 focus:ring-n-blue-9"
          data-email-de-quem
        />
      </div>
      <CampoDeTelefone
        v-else
        v-model="whatsappDeQuem"
        alto
        class="[&_input]:!bg-n-solid-1 [&_[role=combobox]]:!bg-n-solid-1"
        :label="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.WHATSAPP_DE_QUEM')"
        :rotulo-do-pais="$t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.PAIS')"
        :erro-descrito-por="erroDoDestino ? `${id}-destino-erro` : ''"
        data-whatsapp-de-quem
      />
      <p
        v-if="erroDoDestino"
        :id="`${id}-destino-erro`"
        class="m-0 text-sm text-n-ruby-11"
        data-erro-do-destino
      >
        {{ erroDoDestino }}
      </p>

      <div class="flex flex-col gap-2 p-3 rounded-xl bg-n-alpha-1">
        <p class="m-0 text-xs font-semibold text-n-slate-11">
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.A_MENSAGEM') }}
        </p>
        <p
          class="p-3 m-0 overflow-auto text-sm whitespace-pre-wrap break-words rounded-lg max-h-40 bg-n-solid-1 text-n-slate-12 ring-1 ring-inset ring-n-weak"
          data-mensagem-que-vai
        >
          {{ mensagem }}
        </p>
      </div>

      <div class="flex flex-wrap items-center gap-3">
        <BotaoDaJornada
          icone="i-lucide-send"
          data-mandar
          :rotulo="
            meio === 'email'
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIR_EMAIL')
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIR_WHATSAPP')
          "
          @click="mandar"
        />
        <button
          type="button"
          class="px-2 text-base font-semibold underline rounded-lg min-h-12 text-n-blue-11 underline-offset-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-blue-11"
          data-fechar-mandar
          @click="fecharGaveta"
        >
          {{ $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.CANCELAR') }}
        </button>
      </div>

      <div
        v-if="envio"
        role="status"
        class="flex flex-col items-start gap-2 p-3 rounded-xl bg-n-teal-3"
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
            meio === 'email'
              ? $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIU_EMAIL', {
                  destino: destinoEscrito,
                })
              : $t('CANAIS_DE_ATENDIMENTO.CANAL.SITE.MANDAR.ABRIU_WHATSAPP', {
                  destino: destinoEscrito,
                })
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
      </div>
    </div>
  </section>
</template>
