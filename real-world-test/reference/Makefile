PORTNAME=	typerelay-server
PORTVERSION=	0.6.0
PORTREVISION=	1
CATEGORIES=	www

MAINTAINER=	mk@asdfghasdfgh.de
COMMENT=	TypeRelay server component (Node.js)
WWW=		https://typerelay.com

MASTER_SITES=	https://github.com/typerelay/typerelay/archive/refs/heads/
DISTFILES=	develop.tar.gz \
		typerelay-server-nodemodules-${PORTVERSION}.tar.gz
DISTNAME=	typerelay-develop

LICENSE=	AGPLv3
LICENSE_FILE=	${WRKSRC}/LICENSE

USES=		nodejs:24

NO_BUILD=	yes

RUN_DEPENDS=	mongodb80>0:databases/mongodb80

USE_RC_SUBR=	typerelay-server

USERS=		www
GROUPS=		www

do-install:
	${MKDIR} ${STAGEDIR}${PREFIX}/typerelay-server
	${TAR} xf ${DISTDIR}/${DIST_SUBDIR}/typerelay-server-nodemodules-${PORTVERSION}.tar.gz \
		-C ${STAGEDIR}${PREFIX}/typerelay-server
	cd ${WRKSRC} && ${COPYTREE_SHARE} apps/server \
		${STAGEDIR}${PREFIX}/typerelay-server
	${INSTALL_DATA} ${WRKSRC}/pnpm-workspace.yaml \
		${STAGEDIR}${PREFIX}/typerelay-server
	${MKDIR} ${STAGEDIR}${ETCDIR}
	${INSTALL_DATA} ${FILESDIR}/config.env.sample \
		${STAGEDIR}${ETCDIR}/typerelay-server.env

.include <bsd.port.mk>
